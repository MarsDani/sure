# Level three: one category month by month, with its subcategories, who the
# money went to and the largest transactions behind it.
class Analytics::CategoryDetail
  LIST_LIMIT = 8

  Share = Data.define(:name, :total, :count, :share)

  attr_reader :category, :window, :statement

  def initialize(category:, income_statement:, window:)
    @category = category
    @statement = income_statement
    @window = window
  end

  def currency = statement.family.currency

  def row
    @row ||= categories.rows.find { |candidate| candidate.key == key }
  end

  def total = row&.total || 0.to_d
  def monthly_average = row&.monthly_average || 0.to_d

  # The month that cost most, as { label:, value: }.
  def peak
    row&.values&.max_by { |value| value[:value] }
  end

  def trend_chart
    {
      granularity: "month",
      currency: currency,
      series: row ? [ { name: category.display_name, color: categories.color_for(category), values: row.values } ] : []
    }
  end

  def subcategories
    @subcategories ||= shares(entries.group_by { |entry| entry.entryable.category&.display_name })
  end

  def merchants
    @merchants ||= shares(entries.group_by { |entry| entry.entryable.merchant&.name || entry.name })
  end

  def largest
    @largest ||= entries.max_by(LIST_LIMIT) { |entry| converted(entry) }
  end

  # Amount in the family's currency at the entry's own date, or nil without a
  # stored rate. Never asks the provider.
  def converted(entry)
    @converted ||= {}
    @converted.fetch(entry.id) do
      rate = rates.rate(entry.currency, currency, entry.date)
      @converted[entry.id] = rate ? entry.amount * rate : 0.to_d
    end
  end

  def transactions_filter
    {
      categories: [ category.filter_value ],
      types: [ "expense" ],
      start_date: window.period.start_date,
      end_date: window.period.end_date
    }
  end

  private
    def key = IncomeStatement::NetByCategory.key(category)

    def categories
      @categories ||= Analytics::Categories.new(income_statement: statement, window: window)
    end

    def rates
      @rates ||= Family::StoredRates.new(statement.family)
    end

    # Purchases only; the accounts are the ones the statement counts.
    def entries
      @entries ||= begin
        scope = statement.family.transactions.visible.excluding_pending.merge(Entry.excluding_scheduled)
          .in_period(window.period)
          .where(entries: { account_id: statement.eligible_accounts.select(:id), excluded: false })
          .where("entries.amount > 0")
          .where.not(kind: Transaction::BUDGET_EXCLUDED_KINDS)
        scope = category.persisted? ? scope.where(category_id: [ category.id, *category.subcategories.pluck(:id) ]) : scope.where(category_id: nil)

        scope.includes(:category, :merchant, entry: :account).map do |transaction|
          transaction.entry.tap { |entry| entry.association(:entryable).target = transaction }
        end
      end
    end

    def shares(groups)
      sum = entries.sum { |entry| converted(entry) }
      return [] unless sum.positive?

      groups.map do |name, grouped|
        amount = grouped.sum { |entry| converted(entry) }
        Share.new(name: name || Category.uncategorized_name, total: amount, count: grouped.size, share: amount / sum * 100)
      end.max_by(LIST_LIMIT, &:total)
    end
end

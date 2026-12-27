# Level two: spending by top-level category, each with its share, its monthly
# average and how that compares with the months before.
class Analytics::Categories
  # More lines than this can't be told apart on one chart.
  TREND_LINES = 5

  Row = Data.define(:key, :category, :total, :share, :monthly_average, :previous_average, :values) do
    def change = monthly_average - previous_average

    # Nil for a category that is new in this window.
    def change_percent
      previous_average.positive? ? change / previous_average * 100 : nil
    end
  end

  attr_reader :window, :statement

  def initialize(income_statement:, window:)
    @statement = income_statement
    @window = window
  end

  def currency = statement.family.currency

  def total = rows.sum(&:total)

  # Net of refunds, largest first. A category whose refunds outweigh its
  # purchases isn't spending and is left out.
  def rows
    @rows ||= begin
      totals = net_by_key(window.period)
      finished = net_by_key(window.finished_period)
      previous = net_by_key(window.previous_period)
      spending = totals.select { |_, entry| entry[:net].positive? }
      sum = spending.values.sum { |entry| entry[:net] }
      months = window.finished_month_starts.size

      spending.map do |key, entry|
        Row.new(
          key: key,
          category: entry[:category],
          total: entry[:net].to_d,
          share: entry[:net].to_d / sum * 100,
          monthly_average: (finished.dig(key, :net) || 0).to_d / months,
          previous_average: (previous.dig(key, :net) || 0).to_d / months,
          values: monthly_values(key)
        )
      end.sort_by { |row| -row.total }
    end
  end

  # The categories that moved the monthly average most, either way.
  def movers(limit: 3)
    rows.reject { |row| row.change.zero? }.max_by(limit) { |row| row.change.abs }
  end

  def donut_segments
    rows.map do |row|
      {
        id: row.category.id || row.key.to_s,
        name: row.category.display_name,
        amount: row.total.to_f.round(2),
        percentage: row.share.to_f.round(1),
        color: color_for(row.category)
      }
    end
  end

  # The payload multi-series-chart takes.
  def trend_chart
    {
      granularity: "month",
      currency: currency,
      series: rows.first(TREND_LINES).map do |row|
        { name: row.category.display_name, color: color_for(row.category), values: row.values }
      end
    }
  end

  def color_for(category)
    category.color.presence || Category::UNCATEGORIZED_COLOR
  end

  private
    # Subcategories are already part of their parent's total.
    def net_by_key(period)
      @net_by_key ||= {}
      @net_by_key[[ period.start_date, period.end_date ]] ||=
        IncomeStatement::NetByCategory.new(statement, period: period).call.reject { |_, entry| entry[:category].subcategory? }
    end

    def monthly_values(key)
      window.month_starts.map do |start|
        {
          date: start.iso8601,
          label: I18n.l(start, format: :short_month_year),
          short_label: I18n.l(start, format: "%b"),
          value: (net_by_key(window.month_period(start)).dig(key, :net) || 0).to_f.round(2)
        }
      end
    end
end

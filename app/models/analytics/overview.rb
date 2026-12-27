# Level one: income against spending month by month, what is left of it, and
# which way both are heading.
class Analytics::Overview
  # A change smaller than this share of the average reads as "no change".
  FLAT_SHARE = "0.03".to_d

  Trend = Data.define(:direction, :change, :percent)
  Debt = Data.define(:account, :balance, :interest_rate, :monthly_payment)

  attr_reader :window, :statement, :balance_sheet

  def initialize(income_statement:, balance_sheet:, window:)
    @statement = income_statement
    @balance_sheet = balance_sheet
    @window = window
  end

  def currency = balance_sheet.currency

  def bars
    window.month_starts.map do |start|
      totals = month_totals(start)
      {
        date: start,
        label: I18n.l(start, format: :short_month_year),
        short_label: I18n.l(start, format: "%b"),
        income: totals[:income].to_f.round(2),
        expense: totals[:expense].to_f.round(2),
        highlighted: start == window.month_starts.last,
        partial: window.today < start.end_of_month
      }
    end
  end

  def any?
    monthly_totals.any?
  end

  def average_income = average(:income)
  def average_expense = average(:expense)
  def average_surplus = average_income - average_expense

  # Share of income kept, or nil without income.
  def savings_rate
    return nil unless average_income.positive?

    average_surplus / average_income * 100
  end

  def income_trend = trend(:income)
  def expense_trend = trend(:expense)

  def net_worth_series
    @net_worth_series ||= balance_sheet.net_worth_series(period: window.period)
  end

  def total_debt = balance_sheet.liabilities.total

  # What is owed, largest first, each in its own currency.
  def debts
    @debts ||= balance_sheet.liabilities.account_groups.flat_map(&:accounts)
      .reject { |account| account.balance.zero? }
      .map do |account|
        loan = account.accountable if account.loan?
        Debt.new(
          account: account,
          balance: account.balance_money,
          interest_rate: loan&.interest_rate,
          monthly_payment: loan&.monthly_payment
        )
      end
  end

  private
    def monthly_totals
      @monthly_totals ||= statement.monthly_income_expense_totals(period: window.period)
    end

    def month_totals(start)
      monthly_totals[start] || { income: 0.to_d, expense: 0.to_d }
    end

    def average(kind)
      window.finished_month_starts.sum { |start| month_totals(start)[kind] }.to_d / window.finished_month_starts.size
    end

    # The later half of the finished months against the earlier half, so one
    # unusual month doesn't decide it. Nil with too few months to tell.
    def trend(kind)
      values = window.finished_month_starts.map { |start| month_totals(start)[kind].to_d }
      half = values.size / 2
      return nil if half.zero?

      earlier = values.first(half).sum / half
      later = values.last(half).sum / half
      return nil if earlier.zero? && later.zero?

      change = later - earlier
      direction = if change.abs <= [ earlier, later ].max * FLAT_SHARE
        :flat
      else
        change.positive? ? :up : :down
      end

      Trend.new(direction: direction, change: change, percent: earlier.zero? ? nil : change / earlier * 100)
    end
end

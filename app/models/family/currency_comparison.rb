# The family's headline figures for one period, side by side in each display
# currency. Every column converts each amount at its own date's rate, so the
# columns differ by more than a single exchange rate: net worth that grew in
# euros can shrink in dollars, and a falling currency makes it grow on paper.
class Family::CurrencyComparison
  Row = Data.define(
    :currency,
    :net_worth,
    :net_worth_start,
    :income,
    :expenses,
    :missing_currencies
  ) do
    def net_worth_change
      net_worth - net_worth_start
    end

    # Nil without a starting figure to compare against.
    def net_worth_change_percent
      return nil unless net_worth_start.positive?

      net_worth_change / net_worth_start * 100
    end

    def savings
      income - expenses
    end

    # Share of income kept, nil without income.
    def savings_rate
      return nil unless income.positive?

      savings / income * 100
    end

    def complete?
      missing_currencies.empty?
    end
  end

  attr_reader :family, :user, :period

  def initialize(family, user:, period:, currencies: nil)
    @family = family
    @user = user
    @period = period
    @currencies = currencies
  end

  def currencies
    @currencies ||= display_currencies.codes
  end

  def rows
    @rows ||= currencies.map { |code| build_row(code) }
  end

  # The currency the family's net worth grew most in, as a share of where it
  # started. Nil when no row has a starting figure.
  def best_row
    rows.select(&:net_worth_change_percent).max_by(&:net_worth_change_percent)
  end

  private
    def build_row(code)
      view = Family::DisplayCurrencies.view(family, code)
      balance_sheet = BalanceSheet.new(view, user: user)
      income_statement = IncomeStatement.new(view, user: user)
      series = balance_sheet.net_worth_series(period: period)
      net_worth = balance_sheet.net_worth.to_d

      Row.new(
        currency: code,
        net_worth: net_worth,
        net_worth_start: series.values.first&.value&.amount&.to_d || net_worth,
        income: income_statement.income_totals(period: period).total.to_d,
        expenses: income_statement.expense_totals(period: period).total.to_d,
        missing_currencies: display_currencies.missing_rates_for(code)
      )
    end

    def display_currencies
      @display_currencies ||= Family::DisplayCurrencies.new(family)
    end
end

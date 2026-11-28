# The arithmetic behind the dashboard's "grow your wealth" card: what the
# selected period left over each month, and where net worth goes if that pace
# holds. No investment return is assumed, so a projection is a floor rather
# than a forecast; the card says so.
class Family::WealthPlan
  HORIZON_YEARS = [ 1, 5, 10 ].freeze
  DAYS_PER_MONTH = "30.4375".to_d

  Projection = Data.define(:years, :net_worth)

  attr_reader :income, :expenses, :net_worth, :currency

  def initialize(income_statement:, balance_sheet:, period:)
    @period = period
    @currency = balance_sheet.currency
    @income = income_statement.income_totals(period: period).total.to_d
    @expenses = income_statement.expense_totals(period: period).total.to_d
    @net_worth = balance_sheet.net_worth.to_d
  end

  # Nothing to say about saving without income in the period.
  def available?
    income.positive?
  end

  def months
    [ @period.days.to_d / DAYS_PER_MONTH, 1.to_d / DAYS_PER_MONTH ].max
  end

  def monthly_income
    income / months
  end

  def monthly_expenses
    expenses / months
  end

  def monthly_surplus
    monthly_income - monthly_expenses
  end

  # Share of income kept, from -inf to 1. Nil without income.
  def savings_rate
    return nil unless available?

    (income - expenses) / income
  end

  def projections(monthly_surplus: self.monthly_surplus)
    HORIZON_YEARS.map do |years|
      Projection.new(years: years, net_worth: net_worth + monthly_surplus * 12 * years)
    end
  end
end

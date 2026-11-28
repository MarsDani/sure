require "test_helper"

class Family::WealthPlanTest < ActiveSupport::TestCase
  test "computes monthly figures and a savings rate for the period" do
    plan = build_plan(income: 6000, expenses: 4500, net_worth: 20_000, days: 61)

    assert plan.available?
    assert_in_delta 2993.85, plan.monthly_income.to_f, 0.01
    assert_in_delta 748.46, plan.monthly_surplus.to_f, 0.01
    assert_in_delta 0.25, plan.savings_rate.to_f, 0.0001
  end

  test "projects net worth by adding the monthly surplus with no return" do
    plan = build_plan(income: 3000, expenses: 2000, net_worth: 10_000, days: 30)

    projections = plan.projections(monthly_surplus: 1000.to_d)

    assert_equal [ 1, 5, 10 ], projections.map(&:years)
    assert_equal [ 22_000, 70_000, 130_000 ], projections.map { |p| p.net_worth.to_i }
  end

  test "is unavailable without income" do
    plan = build_plan(income: 0, expenses: 500, net_worth: 1000, days: 30)

    assert_not plan.available?
    assert_nil plan.savings_rate
  end

  private
    def build_plan(income:, expenses:, net_worth:, days:)
      income_statement = stub(
        income_totals: stub(total: income.to_d),
        expense_totals: stub(total: expenses.to_d)
      )
      balance_sheet = stub(currency: "USD", net_worth: net_worth.to_d)
      period = stub(days: days)

      Family::WealthPlan.new(income_statement: income_statement, balance_sheet: balance_sheet, period: period)
    end
end

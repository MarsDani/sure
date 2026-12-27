require "test_helper"

class Analytics::OverviewTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @today = Date.new(2026, 7, 15)
    travel_to @today.noon
    @family = families(:empty)
    @user = users(:empty)
    @account = @family.accounts.create!(name: "Main", currency: "USD", balance: 0, owner: @user, accountable: Depository.new)
  end

  test "averages and trends read finished months only" do
    { 3 => 100, 4 => 100, 5 => 300, 6 => 300 }.each { |month, amount| spend(Date.new(2026, month, 10), amount) }
    earn(Date.new(2026, 6, 5), 1_500)
    spend(Date.new(2026, 7, 2), 9_999)

    overview = build(6)

    # February to June: 0, 100, 100, 300, 300
    assert_equal 160, overview.average_expense
    assert_equal 300, overview.average_income
    assert_in_delta 46.7, overview.savings_rate, 0.1
    assert_equal :up, overview.expense_trend.direction
    assert_equal 250, overview.expense_trend.change
  end

  test "bars cover every month and mark the unfinished one" do
    spend(Date.new(2026, 7, 2), 40)

    bars = build(3).bars

    assert_equal [ Date.new(2026, 5, 1), Date.new(2026, 6, 1), Date.new(2026, 7, 1) ], bars.map { |bar| bar[:date] }
    assert_equal [ 0.0, 0.0, 40.0 ], bars.map { |bar| bar[:expense] }
    assert_equal [ false, false, true ], bars.map { |bar| bar[:partial] }
  end

  test "steady spending is flat and no spending has no trend" do
    (2..6).each { |month| spend(Date.new(2026, month, 10), 100) }

    overview = build(6)

    assert_equal :flat, overview.expense_trend.direction
    assert_nil overview.income_trend
    assert_nil overview.savings_rate
  end

  test "debts keep their own currency" do
    @family.accounts.create!(name: "Car loan", currency: "EUR", balance: 7_000, owner: @user,
      accountable: Loan.new(interest_rate: 5, term_months: 48, rate_type: "fixed"))

    debt = build(3).debts.sole

    assert_equal "EUR", debt.balance.currency.iso_code
    assert_equal 5, debt.interest_rate
  end

  private
    def build(months)
      Analytics::Overview.new(
        income_statement: IncomeStatement.new(@family, user: @user),
        balance_sheet: BalanceSheet.new(@family, user: @user),
        window: Analytics::Window.new(months: months, today: @today)
      )
    end

    def spend(date, amount) = create_transaction(account: @account, date: date, amount: amount)
    def earn(date, amount) = create_transaction(account: @account, date: date, amount: -amount)
end

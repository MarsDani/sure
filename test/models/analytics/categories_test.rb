require "test_helper"

class Analytics::CategoriesTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @today = Date.new(2026, 7, 15)
    travel_to @today.noon
    @family = families(:empty)
    @user = users(:empty)
    @account = @family.accounts.create!(name: "Main", currency: "USD", balance: 0, owner: @user, accountable: Depository.new)
    @food = @family.categories.create!(name: "Groceries", color: "#007AFF")
    @cafe = @family.categories.create!(name: "Cafes", color: "#007AFF", parent: @food)
    @rent = @family.categories.create!(name: "Rent", color: "#FF9500")
  end

  test "rows are top-level categories with share, average and change" do
    spend(Date.new(2026, 6, 10), 200, @food)
    spend(Date.new(2026, 5, 10), 100, @cafe)
    spend(Date.new(2026, 6, 1), 700, @rent)
    spend(Date.new(2026, 4, 10), 100, @food)

    rows = categories.rows

    assert_equal [ @rent, @food ], rows.map(&:category)
    assert_equal [ 70.0, 30.0 ], rows.map { |row| row.share.to_f }
    # May and June against March and April
    assert_equal 150, rows.last.monthly_average
    assert_equal 50, rows.last.previous_average
    assert_equal 200, rows.last.change_percent
    assert_nil rows.first.change_percent
    assert_equal [ 100.0, 200.0, 0.0 ], rows.last.values.map { |value| value[:value] }
  end

  test "a category refunded in full is not spending" do
    spend(Date.new(2026, 6, 10), 50, @food)
    spend(Date.new(2026, 6, 12), -80, @food)

    assert_empty categories.rows
  end

  test "detail lists a category's places, subcategories and largest transactions" do
    spend(Date.new(2026, 6, 10), 200, @food, name: "Mercadona")
    spend(Date.new(2026, 6, 12), 50, @food, name: "Mercadona")
    spend(Date.new(2026, 5, 10), 100, @cafe, name: "Bar Pepe")
    spend(Date.new(2026, 6, 1), 700, @rent, name: "Landlord")

    detail = Analytics::CategoryDetail.new(category: @food, income_statement: statement, window: window)

    assert_equal 350, detail.total
    assert_equal [ [ "Mercadona", 250, 2 ], [ "Bar Pepe", 100, 1 ] ], detail.merchants.map { |share| [ share.name, share.total, share.count ] }
    assert_equal [ "Groceries", "Cafes" ], detail.subcategories.map(&:name)
    assert_equal [ 200, 100, 50 ], detail.largest.map(&:amount)
    assert_equal 250.0, detail.peak[:value]
  end

  private
    def window = Analytics::Window.new(months: 3, today: @today)
    def statement = IncomeStatement.new(@family, user: @user)
    def categories = Analytics::Categories.new(income_statement: statement, window: window)

    def spend(date, amount, category, name: "Purchase")
      create_transaction(account: @account, date: date, amount: amount, category: category, name: name)
    end
end

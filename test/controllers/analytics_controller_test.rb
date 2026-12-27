require "test_helper"

class AnalyticsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @category = categories(:food_and_drink)
    create_transaction(account: accounts(:depository), amount: 42, category: @category, name: "Corner shop")
    create_transaction(account: accounts(:depository), amount: 17, name: "Mystery charge")
  end

  test "overview draws income against spending" do
    get analytics_path

    assert_response :ok
    assert_select "[data-controller=bar-chart]"
  end

  test "categories link to each category" do
    get categories_analytics_path(months: 6)

    assert_response :ok
    assert_select "a[href=?]", category_analytics_path(@category, months: 6)
    assert_select "a[href=?]", category_analytics_path(Category::UNCATEGORIZED_FILTER_VALUE, months: 6)
  end

  test "a category shows its transactions" do
    get category_analytics_path(@category)

    assert_response :ok
    assert_match "Corner shop", response.body
  end

  test "uncategorized spending has a page of its own" do
    get category_analytics_path(Category::UNCATEGORIZED_FILTER_VALUE)

    assert_response :ok
    assert_match "Mystery charge", response.body
  end

  test "another family's category is not found" do
    other = families(:empty).categories.create!(name: "Theirs", color: "#007AFF")

    get category_analytics_path(other)

    assert_response :not_found
  end

  test "an unknown number of months falls back to a year" do
    get analytics_path(months: 999)

    assert_response :ok
    assert_select "a[aria-current=true][href=?]", analytics_path(months: 12)
  end
end

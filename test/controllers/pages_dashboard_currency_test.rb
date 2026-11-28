require "test_helper"

class PagesDashboardCurrencyTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
  end

  test "dashboard offers a tab for every display currency" do
    get root_path

    assert_response :ok
    Family::DisplayCurrencies.new(@family).codes.each do |code|
      assert_select ".segmented-control a", text: code
    end
    assert_select ".segmented-control__segment--active", text: @family.currency
  end

  test "dashboard shows figures in the chosen currency and remembers it" do
    get root_path(display_currency: "EUR")

    assert_response :ok
    assert_select ".segmented-control__segment--active", text: "EUR"

    get root_path

    assert_select ".segmented-control__segment--active", text: "EUR"
    assert_equal "USD", @family.reload.currency
  end

  test "choosing the family currency clears the choice" do
    get root_path(display_currency: "EUR")
    get root_path(display_currency: @family.currency)
    get root_path

    assert_select ".segmented-control__segment--active", text: @family.currency
  end

  test "an unknown currency falls back to the family currency" do
    get root_path(display_currency: "XYZ")

    assert_response :ok
    assert_select ".segmented-control__segment--active", text: @family.currency
  end
end

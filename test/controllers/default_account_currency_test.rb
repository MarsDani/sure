require "test_helper"

class DefaultAccountCurrencyTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
  end

  test "preferences save the currency for new accounts" do
    patch user_path(@user), params: { user: { default_account_currency: "RUB", redirect_to: "preferences" } }

    assert_equal "RUB", @user.reload.default_account_currency
  end

  test "a new account starts in the chosen currency" do
    @user.update_default_account_currency("RUB")

    get new_credit_card_path

    assert_response :ok
    assert_select "select[name='account[currency]'] option[selected][value='RUB']"
  end

  test "the preferences page offers the choice" do
    get settings_preferences_path

    assert_response :ok
    assert_select "select[name='user[default_account_currency]']"
  end
end

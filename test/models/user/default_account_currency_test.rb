require "test_helper"

class User::DefaultAccountCurrencyTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
  end

  test "falls back to the family currency" do
    assert_equal @user.family.currency, @user.default_account_currency
  end

  test "keeps a chosen currency in the preferences" do
    @user.update_default_account_currency("rub")

    assert_equal "RUB", @user.reload.default_account_currency
    assert_equal "RUB", @user.preferences["default_account_currency"]
  end

  test "choosing the family currency or a blank clears the choice" do
    @user.update_default_account_currency("RUB")
    @user.update_default_account_currency(@user.family.currency)

    assert_not @user.reload.preferences.key?("default_account_currency")

    @user.update_default_account_currency("RUB")
    @user.update_default_account_currency("")

    assert_not @user.reload.preferences.key?("default_account_currency")
  end

  test "an unknown code is ignored" do
    @user.update_default_account_currency("XYZ")

    assert_equal @user.family.currency, @user.reload.default_account_currency
  end
end

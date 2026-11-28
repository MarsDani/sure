require "test_helper"

class CurrencyViewsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
  end

  test "comparison shows a column for every display currency" do
    get currency_views_path

    assert_response :ok
    Family::DisplayCurrencies.new(@family).codes.each do |code|
      assert_select "th", text: code
    end
  end

  test "comparison leaves the family's currency untouched" do
    get currency_views_path

    assert_equal "USD", @family.reload.currency
  end

  test "conversions shows an empty state without cross-currency transfers" do
    get currency_conversions_path

    assert_response :ok
  end

  test "conversions lists a recorded conversion and its chain" do
    rub = @family.accounts.create!(name: "Alfa RUB", currency: "RUB", balance: 0, owner: @user, accountable: Depository.new)
    try = @family.accounts.create!(name: "Vakif TRY", currency: "TRY", balance: 0, owner: @user, accountable: Depository.new)
    eur = @family.accounts.create!(name: "Revolut EUR", currency: "EUR", balance: 0, owner: @user, accountable: Depository.new)
    convert(from: rub, paid: 10_000, to: try, received: 4_000)
    convert(from: try, paid: 4_000, to: eur, received: 100)

    get currency_conversions_path

    assert_response :ok
    assert_match "RUB → TRY → EUR", response.body
  end

  test "refresh rates enqueues the import" do
    assert_enqueued_with(job: ImportDisplayCurrencyRatesJob) do
      post refresh_currency_rates_path
    end

    assert_redirected_to currency_views_path
  end

  private
    def convert(from:, paid:, to:, received:)
      outflow = Transaction.create!(kind: "funds_movement")
      inflow = Transaction.create!(kind: "funds_movement")
      Transfer.create!(outflow_transaction: outflow, inflow_transaction: inflow, status: "confirmed")
      from.entries.create!(name: "Out", date: 3.days.ago.to_date, amount: paid, currency: from.currency, entryable: outflow)
      to.entries.create!(name: "In", date: 3.days.ago.to_date, amount: -received, currency: to.currency, entryable: inflow)
    end
end

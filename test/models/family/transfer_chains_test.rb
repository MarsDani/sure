require "test_helper"

class Family::TransferChainsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @user = users(:empty)
    @rub = account("Alfa", "RUB")
    @try = account("Vakif", "TRY")
    @eur = account("Revolut", "EUR")
    @usd = account("Wise", "USD")
    @usd_two = account("Bank", "USD")
    @date = 20.days.ago.to_date
    # The family counts in USD: 1 RUB = 0.01, 1 TRY = 0.02, 1 EUR = 1
    { "RUB" => 0.01, "TRY" => 0.02, "EUR" => 1 }.each do |currency, rate|
      ExchangeRate.create!(from_currency: currency, to_currency: "USD", date: @date - 5, rate: rate)
    end
  end

  test "joins hops that carry the same money and adds up what they cost" do
    transfer(@rub, 10_000, @try, 4_750, @date)          # market 5,000 TRY, 5% lost
    transfer(@try, 4_750, @eur, 93.1, @date + 2)        # market 95 EUR, 2% lost

    chain = chains.notable.sole

    assert_equal [ @rub, @try, @eur ], chain.accounts
    assert chain.multi_step?
    assert_in_delta 5 + 1.9, chain.cost.amount, 0.001
    assert_in_delta 6.9, chain.cost_percent, 0.01
    assert_equal "USD", chains.total_cost.currency.iso_code
  end

  test "money that stayed too long or changed in amount starts a new chain" do
    transfer(@rub, 10_000, @try, 5_000, @date)
    transfer(@try, 1_000, @eur, 20, @date + 1)
    transfer(@try, 5_000, @eur, 100, @date + 15)

    assert_equal [ 1, 1, 1 ], chains.all.map { |chain| chain.steps.size }
  end

  test "a withheld fee shows as the cost of a plain transfer" do
    transfer(@usd, 100, @usd_two, 97, @date)

    chain = chains.notable.sole

    assert_equal 3, chain.cost.amount
    assert_in_delta 3, chain.cost_percent, 0.001
  end

  test "a free transfer in one currency is not worth showing" do
    transfer(@usd, 100, @usd_two, 100, @date)

    assert_empty chains.notable
    assert_equal 1, chains.all.size
  end

  test "a hop without a market rate has no cost and is counted as such" do
    gbp = account("Monzo", "GBP")
    transfer(@usd, 100, gbp, 80, @date)

    assert_nil chains.notable.sole.cost
    assert_equal 1, chains.uncounted
    assert_equal 0, chains.total_cost.amount
  end

  test "accounts the user cannot see stay out" do
    transfer(@usd, 100, @usd_two, 97, @date)
    @usd_two.update!(owner: @family.users.create!(email: "other@example.com", password: user_password_test, first_name: "Other", last_name: "User", role: "member"))
    AccountShare.where(account: @usd_two).delete_all

    assert_empty chains.all
  end

  private
    def chains
      @chains ||= Family::TransferChains.new(@family, user: @user, period: Period.custom(start_date: 60.days.ago.to_date, end_date: Date.current))
    end

    def account(name, currency)
      @family.accounts.create!(name: name, currency: currency, balance: 0, owner: @user, accountable: Depository.new)
    end

    def transfer(from, paid, to, received, date)
      out = create_transaction(account: from, amount: paid, currency: from.currency, date: date, kind: "funds_movement")
      into = create_transaction(account: to, amount: -received, currency: to.currency, date: date, kind: "funds_movement")
      Transfer.create!(outflow_transaction: out.transaction, inflow_transaction: into.transaction, status: "confirmed")
    end
end

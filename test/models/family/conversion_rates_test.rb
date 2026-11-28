require "test_helper"

class Family::ConversionRatesTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @rub = @family.accounts.create!(name: "Alfa RUB", currency: "RUB", balance: 0, owner: @user, accountable: Depository.new)
    @try = @family.accounts.create!(name: "Vakif TRY", currency: "TRY", balance: 0, owner: @user, accountable: Depository.new)
    @eur = @family.accounts.create!(name: "Revolut EUR", currency: "EUR", balance: 0, owner: @user, accountable: Depository.new)
    @period = Period.custom(start_date: 60.days.ago.to_date, end_date: Date.current)
  end

  test "averages direct conversions by volume, fees included" do
    convert(from: @rub, paid: 10_000, to: @try, received: 4_000, date: 20.days.ago.to_date)
    convert(from: @rub, paid: 30_000, to: @try, received: 11_000, date: 10.days.ago.to_date, source_fee: 1_000)

    pair = rates.direct.sole

    assert_equal [ "RUB", "TRY" ], [ pair.from, pair.to ]
    assert_equal 2, pair.count
    assert_equal 40_000, pair.paid
    assert_equal 15_000, pair.received
    assert_in_delta 15_000.0 / 40_000, pair.rate, 1e-9
  end

  test "chains a conversion through an intermediate currency" do
    convert(from: @rub, paid: 10_000, to: @try, received: 4_000, date: 20.days.ago.to_date)
    convert(from: @try, paid: 4_000, to: @eur, received: 100, date: 18.days.ago.to_date)

    chain = rates.chains.sole

    assert_equal "RUB", chain.from
    assert_equal "EUR", chain.to
    assert_equal [ "TRY" ], chain.via
    assert_in_delta 0.4 * 0.025, chain.rate, 1e-9
    assert_equal chain, rates.best("RUB", "EUR")
    assert_nil rates.advantage_over_direct(chain)
  end

  test "compares a chain with the direct rate for the same pair" do
    convert(from: @rub, paid: 10_000, to: @try, received: 4_000, date: 20.days.ago.to_date)
    convert(from: @try, paid: 4_000, to: @eur, received: 100, date: 18.days.ago.to_date)
    convert(from: @rub, paid: 10_000, to: @eur, received: 90, date: 15.days.ago.to_date)

    chain = rates.chains.find { |route| route.from == "RUB" && route.to == "EUR" }

    assert_in_delta (0.01 / 0.009 - 1) * 100, rates.advantage_over_direct(chain), 1e-6
    assert_equal chain, rates.best("RUB", "EUR")
  end

  test "measures the loss against the stored market rate" do
    ExchangeRate.create!(from_currency: "RUB", to_currency: "TRY", date: 20.days.ago.to_date, rate: 0.5)
    convert(from: @rub, paid: 10_000, to: @try, received: 4_000, date: 20.days.ago.to_date)

    pair = rates.direct.sole

    assert_in_delta 0.5, pair.market_rate, 1e-9
    assert_in_delta 20, pair.loss_percent, 1e-9
  end

  test "ignores same-currency transfers and transfers outside the period" do
    usd = accounts(:depository)
    other_usd = @family.accounts.create!(name: "Second USD", currency: "USD", balance: 0, owner: @user, accountable: Depository.new)
    convert(from: usd, paid: 100, to: other_usd, received: 100, date: 5.days.ago.to_date)
    convert(from: @rub, paid: 10_000, to: @try, received: 4_000, date: 200.days.ago.to_date)

    assert_not rates.any?
  end

  private
    def rates
      Family::ConversionRates.new(@family, user: @user, period: @period)
    end

    def convert(from:, paid:, to:, received:, date:, source_fee: 0)
      outflow = Transaction.create!(kind: "funds_movement")
      inflow = Transaction.create!(kind: "funds_movement")
      transfer = Transfer.create!(outflow_transaction: outflow, inflow_transaction: inflow, status: "confirmed")

      from.entries.create!(name: "To #{to.name}", date: date, amount: paid - source_fee, currency: from.currency, entryable: outflow)
      to.entries.create!(name: "From #{from.name}", date: date, amount: -received, currency: to.currency, entryable: inflow)

      if source_fee.positive?
        from.entries.create!(name: "Fee", date: date, amount: source_fee, currency: from.currency, entryable: Transaction.new(transfer_id: transfer.id))
      end

      transfer
    end
end

require "test_helper"

class Family::DisplayCurrenciesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  setup do
    @family = families(:dylan_family)
    @display = Family::DisplayCurrencies.new(@family)
  end

  test "lists the family currency first, then the configured ones" do
    assert_equal [ @family.currency, *(%w[EUR USD TRY RUB] - [ @family.currency ]) ], @display.codes
  end

  test "DISPLAY_CURRENCIES overrides the configured set" do
    with_env_overrides("DISPLAY_CURRENCIES" => "gbp, try") do
      assert_equal %w[GBP TRY], Family::DisplayCurrencies.configured_codes
    end
  end

  test "a view swaps only the currency and cannot be saved" do
    view = Family::DisplayCurrencies.view(@family, "TRY")

    assert_equal "TRY", view.currency
    assert_equal @family.id, view.id
    assert view.readonly?
    assert_raises(ActiveRecord::ReadOnlyRecord) { view.save! }
    assert_equal "USD", @family.reload.currency
  end

  test "a view in the family's own currency is the family itself" do
    assert_same @family, Family::DisplayCurrencies.view(@family, @family.currency)
  end

  test "rate pairs cover every currency used into every display currency" do
    @family.accounts.create!(name: "Alfa RUB", currency: "RUB", balance: 0, accountable: Depository.new)

    pairs = @display.rate_pairs.map { |pair| [ pair[:source], pair[:target] ] }

    assert_includes pairs, %w[RUB EUR]
    assert_includes pairs, %w[RUB TRY]
    assert_includes pairs, %w[USD RUB]
    assert_not_includes pairs, %w[RUB RUB]
  end

  test "reports currencies without a stored rate" do
    @family.accounts.create!(name: "Alfa RUB", currency: "RUB", balance: 0, accountable: Depository.new)
    ExchangeRate.where(to_currency: "EUR").delete_all
    ExchangeRate.create!(from_currency: "USD", to_currency: "EUR", date: Date.current, rate: 0.9)

    missing = @display.missing_rates_for("EUR")

    assert_includes missing, "RUB"
    assert_not_includes missing, "USD"
    assert_not_includes missing, "EUR"
  end

  test "enqueues the rate import at most once per throttle window" do
    Rails.cache.delete("display_currency_rates:#{@family.id}")

    with_memory_cache do
      assert_enqueued_with(job: ImportDisplayCurrencyRatesJob) { assert @display.enqueue_rate_import }
      assert_no_enqueued_jobs { assert_not @display.enqueue_rate_import }
    end
  end

  private
    def with_memory_cache
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      yield
    ensure
      Rails.cache = original
    end
end

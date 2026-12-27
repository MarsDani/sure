require "test_helper"

class Security::PerformanceTest < ActiveSupport::TestCase
  setup do
    @security = Security.create!(ticker: "PERF", exchange_operating_mic: "XNAS")
    @today = Date.new(2026, 7, 15)
  end

  test "a steady climb has returns, no fall and little volatility" do
    fill { |index| 100 + index * 0.1 }

    performance = Security::Performance.new(@security, today: @today)

    assert performance.return_1m.positive?
    assert performance.return_1y > performance.return_3m
    assert_equal 0.0, performance.max_drawdown
    assert performance.volatility < 1
    assert performance.distance_from_long_average.positive?
  end

  test "the deepest fall is measured from the peak before it" do
    fill { |index| index < 300 ? 200 : 150 }

    assert_in_delta 25.0, Security::Performance.new(@security, today: @today).max_drawdown, 0.001
  end

  test "too little history gives no figures" do
    @security.prices.create!(date: @today, price: 10, currency: "USD")

    performance = Security::Performance.new(@security, today: @today)

    assert_equal 10, performance.last_price
    assert_nil performance.return_1m
    assert_nil performance.volatility
    assert_nil performance.max_drawdown
    assert_nil performance.distance_from_long_average
    assert_equal :unknown, InvestmentProfile.find("moderate").fit(performance)
  end

  test "a calm grower fits the moderate and long-term profiles, not the aggressive one" do
    fill { |index| 100 + index * 0.02 }

    performance = Security::Performance.new(@security, today: @today)

    assert_equal :good, InvestmentProfile.find("moderate").fit(performance)
    assert_equal :good, InvestmentProfile.find("long_term").fit(performance)
    assert_equal :poor, InvestmentProfile.find("aggressive").fit(performance)
  end

  private
    # A price for every weekday of the last 20 months, oldest first.
    def fill
      dates = ((@today - 20.months)..@today).reject(&:on_weekend?)
      Security::Price.insert_all!(dates.each_with_index.map { |date, index| { security_id: @security.id, date: date, price: yield(index), currency: "USD" } })
    end
end

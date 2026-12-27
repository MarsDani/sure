# How a security has behaved, from its stored daily prices: returns, how
# widely it swings, its deepest fall and where it stands against its own
# average. Every figure is nil when there is too little history for it.
class Security::Performance
  HISTORY = 2.years
  TRADING_DAYS = 252
  LONG_AVERAGE_DAYS = 200
  MIN_DAYS_FOR_RISK = 60
  # A price this much older than the date asked for says nothing about it.
  MAX_GAP_DAYS = 10

  attr_reader :security, :today

  def initialize(security, today: Date.current)
    @security = security
    @today = today
  end

  def available? = closes.size > 1

  def currency = @currency ||= latest_price&.currency

  def last_price = latest_price&.price
  def last_date = latest_price&.date

  def return_1m = return_since(today - 1.month)
  def return_3m = return_since(today - 3.months)
  def return_1y = return_since(today - 1.year)

  # Standard deviation of daily returns over the last year, a year's worth, in percent.
  def volatility
    return @volatility if defined?(@volatility)

    returns = year_closes.each_cons(2).map { |(_, before), (_, after)| (after / before - 1).to_f }
    @volatility = if returns.size >= MIN_DAYS_FOR_RISK
      mean = returns.sum / returns.size
      variance = returns.sum { |value| (value - mean)**2 } / (returns.size - 1)
      Math.sqrt(variance * TRADING_DAYS) * 100
    end
  end

  # The deepest fall from a peak within the last year, in percent, as a
  # positive number.
  def max_drawdown
    return nil if year_closes.size < MIN_DAYS_FOR_RISK

    peak = 0.to_d
    year_closes.map do |_, price|
      peak = [ peak, price ].max
      (1 - price / peak).to_f * 100
    end.max
  end

  # Percent above (positive) or below the average of the last 200 prices.
  def distance_from_long_average
    prices = closes.last(LONG_AVERAGE_DAYS).map(&:last)
    return nil if prices.size < LONG_AVERAGE_DAYS

    average = prices.sum / prices.size
    ((prices.last / average) - 1).to_f * 100
  end

  def to_h
    {
      last_price: last_price&.to_f,
      currency: currency,
      as_of: last_date&.iso8601,
      return_1m_percent: return_1m&.round(1),
      return_3m_percent: return_3m&.round(1),
      return_1y_percent: return_1y&.round(1),
      volatility_percent: volatility&.round(1),
      max_drawdown_1y_percent: max_drawdown&.round(1),
      distance_from_200_day_average_percent: distance_from_long_average&.round(1)
    }
  end

  private
    def latest_price
      @latest_price ||= security.prices.where(date: ..today).order(date: :desc).first
    end

    # [[date, price]], oldest first. Gap-filled days repeat the last price and
    # would make the security look calmer than it is, so only weekdays with a
    # real price count.
    def closes
      @closes ||= if latest_price
        security.prices
          .where(currency: currency, provisional: false, date: (today - HISTORY)..today)
          .order(:date)
          .pluck(:date, :price)
          .reject { |date, price| date.on_weekend? || !price.positive? }
      else
        []
      end
    end

    def year_closes
      @year_closes ||= closes.select { |date, _| date >= today - 1.year }
    end

    def return_since(date)
      start = closes.reverse_each.find { |close_date, _| close_date <= date }
      return nil if start.nil? || (date - start.first).to_i > MAX_GAP_DAYS

      ((closes.last.last / start.last) - 1).to_f * 100
    end
end

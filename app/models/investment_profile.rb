# Three ways to invest, each a set of plain checks on how a security has
# behaved. A check says whether past swings and trend suit that way of
# investing; it is not a forecast and not a recommendation to buy.
class InvestmentProfile
  Check = Data.define(:key, :passed)

  RULES = {
    # Little tolerance for falls: calm, and not in a slump.
    moderate: {
      calm: ->(p) { p.volatility && p.volatility <= 22 },
      shallow_falls: ->(p) { p.max_drawdown && p.max_drawdown <= 20 },
      not_falling: ->(p) { p.return_1y && p.return_1y >= 0 }
    },
    # Years to wait: swings matter less than the direction.
    long_term: {
      grew_over_year: ->(p) { p.return_1y && p.return_1y.positive? },
      above_long_average: ->(p) { p.distance_from_long_average && p.distance_from_long_average >= 0 },
      bearable_swings: ->(p) { p.volatility && p.volatility <= 40 }
    },
    # Looks for movement and accepts deep falls for it.
    aggressive: {
      strong_momentum: ->(p) { p.return_3m && p.return_3m >= 8 },
      above_long_average: ->(p) { p.distance_from_long_average && p.distance_from_long_average >= 0 },
      lively: ->(p) { p.volatility && p.volatility >= 25 }
    }
  }.freeze

  KEYS = RULES.keys.map(&:to_s).freeze

  attr_reader :key

  def self.all = KEYS.map { |key| new(key) }

  def self.find(key)
    new(key) if KEYS.include?(key.to_s)
  end

  def initialize(key)
    @key = key.to_s
  end

  def checks(performance)
    RULES.fetch(key.to_sym).map { |name, rule| Check.new(key: name.to_s, passed: !!rule.call(performance)) }
  end

  # :good when every check passes, :partial when most do, :poor otherwise and
  # :unknown without enough price history to judge.
  def fit(performance)
    return :unknown if performance.volatility.nil?

    passed = checks(performance).count(&:passed)
    return :good if passed == RULES.fetch(key.to_sym).size

    passed >= 2 ? :partial : :poor
  end
end

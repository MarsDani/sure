# Exchange rates already in the database, for pages that must never wait on
# the provider: the pair itself, else its inverse, else the cross through the
# family's currency, which every account currency is synced against.
class Family::StoredRates
  def initialize(family)
    @family_currency = family.currency
    @rates = {}
  end

  # Units of `to` per unit of `from` on the date, or nil.
  def rate(from, to, date)
    return 1.to_d if from == to

    key = [ from, to, date ]
    return @rates[key] if @rates.key?(key)

    @rates[key] = pair(from, to, date) || cross(from, to, date)
  end

  private
    def pair(from, to, date)
      stored(from, to, date) || stored(to, from, date)&.then { |rate| 1 / rate }
    end

    def cross(from, to, date)
      return if [ from, to ].include?(@family_currency)

      first = pair(from, @family_currency, date)
      second = pair(@family_currency, to, date)
      first * second if first && second
    end

    def stored(from, to, date)
      rate = ExchangeRate.find_stored_rate(from: from, to: to, date: date)&.rate&.to_d
      rate if rate&.positive?
    end
end

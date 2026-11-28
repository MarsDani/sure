# The currencies a family's figures can be shown in, and the exchange rates
# that takes. A view in another currency is the family itself with only its
# currency swapped, read-only, so BalanceSheet and IncomeStatement convert
# every amount at its own date's rate exactly as they do for the primary one.
# Those conversions read stored rates only, so each currency the family uses
# needs stored rates into each display currency; #import_rates! fetches them.
class Family::DisplayCurrencies
  DEFAULT_CODES = %w[EUR USD TRY RUB].freeze
  ENQUEUE_THROTTLE = 10.minutes

  class << self
    # DISPLAY_CURRENCIES="EUR,USD,TRY,RUB" overrides the default set.
    def configured_codes
      raw = ENV["DISPLAY_CURRENCIES"].presence
      codes = raw ? raw.split(/[\s,;]+/) : DEFAULT_CODES
      codes.filter_map { |code| Family.normalize_currency_code(code) }.uniq
    end

    # The family as if its primary currency were `code`. Never saved: the
    # record is read-only, so a stray write raises instead of changing the
    # family's real currency.
    def view(family, code)
      code = Family.normalize_currency_code(code)
      return family if code.blank? || code == family.currency

      Family.instantiate(family.attributes_before_type_cast.merge("currency" => code)).tap(&:readonly!)
    end
  end

  attr_reader :family

  def initialize(family)
    @family = family
  end

  # The primary currency first, then the configured ones.
  def codes
    @codes ||= [ family.currency, *self.class.configured_codes ].compact.uniq
  end

  def include?(code)
    codes.include?(Family.normalize_currency_code(code))
  end

  # Every currency an amount of this family can be in.
  def source_currencies
    @source_currencies ||= [
      family.currency,
      *family.accounts.distinct.pluck(:currency),
      *family.entries.distinct.pluck(:currency)
    ].filter_map { |code| Family.normalize_currency_code(code) }.uniq
  end

  # [{ source:, target:, start_date: }] for every currency used into every
  # display currency, from the family's first entry.
  def rate_pairs(start_date: nil)
    start_date ||= family.entries.minimum(:date) || MarketDataImporter::SNAPSHOT_DAYS.days.ago.to_date

    codes.flat_map do |target|
      (source_currencies - [ target ]).map { |source| { source: source, target: target, start_date: start_date } }
    end
  end

  # Currencies whose amounts a view in `code` cannot convert yet.
  def missing_rates_for(code)
    ExchangeRate.currencies_without_rate(source_currencies, to: Family.normalize_currency_code(code))
  end

  def missing_rates?
    codes.any? { |code| missing_rates_for(code).any? }
  end

  # Fetches the rates in the background, at most once per throttle window.
  # Returns whether a job was enqueued.
  def enqueue_rate_import
    key = "display_currency_rates:#{family.id}"
    return false unless Rails.cache.write(key, true, expires_in: ENQUEUE_THROTTLE, unless_exist: true)

    ImportDisplayCurrencyRatesJob.perform_later(family)
    true
  end

  # @return [Integer] rates stored
  def import_rates!(clear_cache: false)
    return 0 unless ExchangeRate.provider

    rate_pairs.sum do |pair|
      ExchangeRate.import_provider_rates(
        from: pair[:source],
        to: pair[:target],
        start_date: pair[:start_date],
        end_date: Date.current,
        clear_cache: clear_cache
      ).to_i
    rescue => e
      DebugLogEntry.capture(
        category: "provider_sync_error",
        level: "error",
        message: "Could not import display currency rates: #{e.class}: #{e.message}",
        source: self.class.name,
        family: family,
        provider: ExchangeRate.provider_name,
        metadata: { from_currency: pair[:source], to_currency: pair[:target] }
      )
      0
    end
  end
end

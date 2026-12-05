# frozen_string_literal: true

# Reads which bank, which kind of account and which currency a statement is
# for from the statement's own text, so it can be matched to one of the
# family's accounts even when its filename says nothing ("Download.PDF").
#
# Only conclusions are kept: the bank key, the kind, the currency, the last
# digits of the account number, contract dates and a bounded set of amounts.
# The text itself, names, addresses and full account numbers are not.
class AccountStatement::DocumentProfile
  Institution = Data.define(:key, :name, :document_pattern, :account_pattern)

  INSTITUTIONS = [
    Institution.new(key: "alfa_bank", name: "Альфа-Банк",
                    document_pattern: /альфа[\s-]?банк|alfa[\s-]?bank|alfabank/,
                    account_pattern: /альфа|alfa/),
    Institution.new(key: "ozon_bank", name: "Озон Банк",
                    document_pattern: /озон[\s»"]*банк|ozon[\s-]?bank|ozonbank/,
                    account_pattern: /озон|ozon/),
    Institution.new(key: "vakifbank", name: "VakıfBank",
                    document_pattern: /vak[ıi]f\s?bank|vak[ıi]flar bankas/,
                    account_pattern: /vak[ıi]f/),
    Institution.new(key: "revolut", name: "Revolut",
                    document_pattern: /revolut (?:bank|ltd|payments)/,
                    account_pattern: /rev[oa]?lut|револют/),
    Institution.new(key: "paypal", name: "PayPal",
                    document_pattern: /paypal \(europe\)|paypal europe|paypal inc/,
                    account_pattern: /pay\s?pal|пейпал/),
    Institution.new(key: "tbank", name: "Т-Банк",
                    document_pattern: /т-банк|тинькофф|tinkoff|tbank\.ru/,
                    account_pattern: /т-?банк|тинькофф|tinkoff|t-?bank/)
  ].freeze

  # IBAN bank identifiers, which name the bank more reliably than any text:
  # a Turkish statement mentions every merchant it paid, Revolut included.
  IBAN_BANKS = {
    /\Atr\d{2}00015/ => "vakifbank",
    /\Aes\d{2}1583/ => "revolut",
    /\Alt\d{2}325/ => "revolut"
  }.freeze

  # Layouts that never print the bank's name in a recognisable form.
  SIGNATURES = {
    "vakifbank" => /vb cust\. no|vakifbank\.com\.tr/,
    "paypal" => /(?:historial de transacciones|transaction history)[\s\S]*(?:bruto|gross)\s+(?:tarifa|fee)\s+(?:neto|net)/
  }.freeze

  KIND_PATTERNS = [
    [ "credit_card", /выписка по кредитной карте|credit card statement|kredi kart[ıi]/ ],
    [ "loan", /выписка по кредиту(?![а-яё])|кредит наличными|ипотечн|loan statement/ ],
    [ "depository", /справка о движении|выписка по (?:счету|счёту)|выписка для [a-z]{3}|extracto en [a-z]{3}|account transactions|historial de transacciones|transaction history|statement for [a-z]{3}/ ]
  ].freeze

  # The currency is printed in the statement's title by most banks.
  TITLE_CURRENCY = /(?:выписка для|extracto en|statement for|statement in)\s+([a-z]{3})(?![a-z])/
  NAMED_CURRENCIES = {
    /валюта:\s*российский рубль/ => "RUB",
    /валюта:\s*доллар сша/ => "USD",
    /валюта:\s*евро/ => "EUR",
    /vades[iı]̇?z\s+(?:tl|try)(?![a-z])/ => "TRY"
  }.freeze

  # Russian account numbers carry the currency in digits six to eight.
  RUSSIAN_ACCOUNT_NUMBER = /(?<!\d)4[0-5]\d{3}(\d{3})\d{12}(?!\d)/
  RUSSIAN_CURRENCY_CODES = { "810" => "RUB", "643" => "RUB", "978" => "EUR", "840" => "USD", "949" => "TRY" }.freeze

  CURRENCY_TOKENS = {
    "RUB" => /(?<![a-z])ru[br](?![a-z])|₽|рубл/,
    "TRY" => /(?<![a-z])(?:try|tl)(?![a-z])|₺/,
    "EUR" => /(?<![a-z])eur(?![a-z])|€/,
    "USD" => /(?<![a-z])usd(?![a-z])|\$/
  }.freeze

  CONTRACT_DATE = /№\s*[^\s]+\s+от\s+(\d{2}\.\d{2}\.\d{4})/
  AMOUNT = /(?<![\d.,])(\d{1,3}(?:[\s ]\d{3})*,\d{2})\s*(?:rur|rub|₽|руб)/
  MAX_AMOUNTS = 40
  HEADER_LENGTH = 600

  attr_reader :institution_key, :account_kind, :currency, :account_last4, :contract_dates, :amounts

  class << self
    def detect(text)
      profile = new(text.to_s)
      profile if profile.detected?
    end

    def institution(key)
      INSTITUTIONS.find { |institution| institution.key == key }
    end

    # The bank an account belongs to, read from its name and institution.
    def institution_key_for_account_text(text)
      normalized = text.to_s.downcase
      return nil if normalized.blank?

      INSTITUTIONS.find { |institution| normalized.match?(institution.account_pattern) }&.key
    end

    def from_output(output)
      data = output.is_a?(Hash) ? output["document"] : nil
      return nil unless data.is_a?(Hash)

      allocate.tap { |profile| profile.send(:load, data) }
    end
  end

  def initialize(text)
    @text = text.dup.force_encoding(Encoding::UTF_8).scrub("").unicode_normalize(:nfc).downcase
    @institution_key = detect_institution
    @account_kind = detect_kind
    @currency = detect_currency
    @account_last4 = detect_account_last4
    @contract_dates = detect_contract_dates
    @amounts = detect_amounts
  end

  def detected?
    institution_key.present? || account_kind.present? || currency.present?
  end

  def institution_name
    self.class.institution(institution_key)&.name
  end

  def to_output
    {
      "institution" => institution_key,
      "kind" => account_kind,
      "currency" => currency,
      "contract_dates" => contract_dates.map(&:iso8601),
      "amounts" => amounts.map { |amount| amount.to_s("F") }
    }.compact_blank
  end

  private
    attr_reader :text

    def load(data)
      @institution_key = data["institution"].presence
      @account_kind = data["kind"].presence
      @currency = data["currency"].presence
      @account_last4 = nil
      @contract_dates = Array(data["contract_dates"]).filter_map { |value| Date.iso8601(value.to_s) rescue nil }
      @amounts = Array(data["amounts"]).filter_map { |value| BigDecimal(value.to_s) rescue nil }
    end

    def detect_institution
      iban_institution ||
        name_in(text.first(HEADER_LENGTH)) ||
        SIGNATURES.find { |_key, pattern| text.match?(pattern) }&.first ||
        earliest_name
    end

    def iban_institution
      text.scan(/iban\s*:?\s*([a-z]{2}\d{2}(?:\s?[0-9a-z]{4}){2,7})/).each do |(iban)|
        compact = iban.delete(" ")
        IBAN_BANKS.each { |pattern, key| return key if compact.match?(pattern) }
      end
      nil
    end

    def name_in(fragment)
      INSTITUTIONS.find { |institution| fragment.match?(institution.document_pattern) }&.key
    end

    def earliest_name
      INSTITUTIONS.filter_map do |institution|
        position = text =~ institution.document_pattern
        [ position, institution.key ] if position
      end.min_by(&:first)&.last
    end

    def detect_kind
      KIND_PATTERNS.find { |_kind, pattern| text.match?(pattern) }&.first
    end

    def detect_currency
      if (code = text.match(TITLE_CURRENCY)&.captures&.first&.upcase) && known_currency?(code)
        return code
      end

      NAMED_CURRENCIES.each { |pattern, code| return code if text.match?(pattern) }

      if (code = RUSSIAN_CURRENCY_CODES[text.match(RUSSIAN_ACCOUNT_NUMBER)&.captures&.first])
        return code
      end

      dominant_currency
    end

    # The one currency the text mentions far more than any other, if any.
    def dominant_currency
      counts = CURRENCY_TOKENS.transform_values { |pattern| text.scan(pattern).size }
      ranked = counts.sort_by { |_code, count| -count }
      (top, top_count), (_, second_count) = ranked
      top if top_count >= 3 && top_count >= second_count * 3
    end

    def known_currency?(code)
      Money::Currency.new(code)
      true
    rescue Money::Currency::UnknownCurrencyError, ArgumentError
      false
    end

    def detect_account_last4
      text.match(/(?<!\d)4[0-5]\d{18}(?!\d)/)&.to_s&.last(4)
    end

    def detect_contract_dates
      text.scan(CONTRACT_DATE).flatten.filter_map do |value|
        Date.strptime(value, "%d.%m.%Y")
      rescue Date::Error
        nil
      end.uniq.first(5)
    end

    def detect_amounts
      text.scan(AMOUNT).flatten.filter_map do |value|
        BigDecimal(value.gsub(/[\s ]/, "").tr(",", "."))
      rescue ArgumentError
        nil
      end.uniq.first(MAX_AMOUNTS)
    end
end

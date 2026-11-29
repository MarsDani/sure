# The currency a new account starts in. Kept per user in the preferences JSON,
# so it needs no column; without one the family's currency is used.
module User::DefaultAccountCurrency
  extend ActiveSupport::Concern

  def default_account_currency
    Family.normalize_currency_code(preferences&.dig("default_account_currency")) || family&.currency
  end

  # @param value [String, nil] an ISO code; blank goes back to the family's currency
  def update_default_account_currency(value)
    code = Family.normalize_currency_code(value)

    with_locked_preferences do |prefs|
      if code && code != family&.currency
        prefs["default_account_currency"] = code
      else
        prefs.delete("default_account_currency")
      end
    end
  end
end

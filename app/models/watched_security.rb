# A share or fund the family keeps an eye on, owned or not. Its prices are
# imported like those of a held security, so it can be assessed.
class WatchedSecurity < ApplicationRecord
  # Enough for a one-year return and a 200-day average on its first day.
  PRICE_HISTORY = 24.months

  belongs_to :family
  belongs_to :security

  validates :security_id, uniqueness: { scope: :family_id }

  def self.price_window(today: Date.current)
    Security::Price::ImportWindows::Window.new(start_date: (today - PRICE_HISTORY).to_date, end_date: today)
  end

  def performance
    @performance ||= Security::Performance.new(security)
  end

  def import_prices!
    window = self.class.price_window
    security.import_provider_details
    security.import_provider_prices(start_date: window.start_date, end_date: window.end_date)
  end
end

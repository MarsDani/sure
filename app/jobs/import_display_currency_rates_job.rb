# Stores the exchange rates a family needs to see its figures in each display
# currency (Family::DisplayCurrencies), from its first entry to today. Without
# a family it runs for every family, as the daily schedule does.
class ImportDisplayCurrencyRatesJob < ApplicationJob
  queue_as :scheduled

  def perform(family = nil)
    families = family ? [ family ] : Family.all
    families.each { |f| Family::DisplayCurrencies.new(f).import_rates! }
  end
end

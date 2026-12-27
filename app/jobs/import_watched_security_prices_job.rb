class ImportWatchedSecurityPricesJob < ApplicationJob
  queue_as :medium_priority

  def perform(family)
    family.watched_securities.includes(:security).find_each(&:import_prices!)
  end
end

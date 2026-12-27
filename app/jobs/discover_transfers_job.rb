class DiscoverTransfersJob < ApplicationJob
  queue_as :medium_priority

  def perform(family)
    Transfer::Discovery.new(family).run
  rescue Provider::Error => error
    DebugLogEntry.capture(
      category: "transfer_discovery",
      level: "warn",
      message: "Transfer discovery failed: #{error.message}",
      source: self.class.name,
      family: family
    )
  end
end

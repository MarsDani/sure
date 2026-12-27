# This fork's product shape: one household, Claude as the only AI provider, and
# bank statements as the only way data gets in. PERSONAL_EDITION=false brings
# back upstream's full set of integrations.
#
# The code behind a retired integration stays in the tree so upstream changes
# keep merging. What makes it retired is enforced where it would be reached
# (Provider::Registry, Ai::LegacyEnvConfig, Provider::Factory, the
# RetiredIntegrations concern), not by hiding links alone.
module PersonalEdition
  # Controllers whose only job is connecting to a bank, broker or exchange,
  # or handing data to a third-party client. The *_items controllers are
  # matched by name, so an integration merged from upstream is covered too.
  RETIRED_CONTROLLERS = %w[settings/providers settings/classifiers settings/api_keys settings/mcp].freeze

  # Still reachable, so a connection made before the switch can be removed.
  ALLOWED_ACTIONS = %w[destroy].freeze

  class << self
    def enabled?
      Rails.configuration.x.personal_edition == true
    end

    def retired?(controller_path, action_name)
      return false unless enabled?
      return false if ALLOWED_ACTIONS.include?(action_name.to_s)

      RETIRED_CONTROLLERS.include?(controller_path) || controller_path.split("/").first.end_with?("_items")
    end
  end
end

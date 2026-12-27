# Turns away requests for the integrations a personal edition doesn't have.
module RetiredIntegrations
  extend ActiveSupport::Concern

  included do
    before_action :redirect_retired_integration
    helper_method :personal_edition?
  end

  private
    def personal_edition?
      PersonalEdition.enabled?
    end

    def redirect_retired_integration
      return unless PersonalEdition.retired?(controller_path, action_name)

      redirect_to root_path, alert: t("personal_edition.retired_integration")
    end
end

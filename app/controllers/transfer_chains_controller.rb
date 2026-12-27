class TransferChainsController < ApplicationController
  include Periodable

  before_action :require_non_guest!, only: :discover

  def index
    # Transfers between currencies are rare, so a month says little.
    @period = Period.from_key("last_365_days") if params[:period].blank? && params[:start_date].blank?
    @chains = Family::TransferChains.new(Current.family, user: Current.user, period: @period)
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("currency_views.title"), currency_views_path ], [ t("currency_views.tabs.chains"), nil ] ]
  end

  def discover
    DiscoverTransfersJob.perform_later(Current.family)
    redirect_to transfer_chains_path, notice: t(".started")
  end
end

class WatchedSecuritiesController < ApplicationController
  before_action :require_non_guest!, except: :index

  def index
    @watched = Current.family.watched_securities.includes(:security).sort_by { |item| item.security.ticker }
    @profiles = InvestmentProfile.all
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.portfolio"), portfolio_path ], [ t("watched_securities.title"), nil ] ]
  end

  def create
    security = resolve_security
    return redirect_to watchlist_path, alert: t(".not_found") if security.nil?

    Current.family.watched_securities.find_or_create_by!(security: security)
    ImportWatchedSecurityPricesJob.perform_later(Current.family)
    redirect_to watchlist_path, notice: t(".added", ticker: security.ticker)
  end

  def destroy
    Current.family.watched_securities.find(params[:id]).destroy!
    redirect_to watchlist_path, notice: t(".removed"), status: :see_other
  end

  def refresh
    ImportWatchedSecurityPricesJob.perform_later(Current.family)
    redirect_to watchlist_path, notice: t(".started")
  end

  private
    # A security no price source knows can't be assessed, so it isn't added.
    def resolve_security
      picked = params.dig(:watched_security, :ticker).to_s.strip
      return if picked.blank?

      parsed = Security.parse_combobox_id(picked)
      security = Security::Resolver.new(
        parsed[:ticker],
        exchange_operating_mic: parsed[:exchange_operating_mic],
        price_provider: parsed[:price_provider]
      ).resolve
      security unless security&.offline?
    end
end

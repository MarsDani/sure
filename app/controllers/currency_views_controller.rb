# The family's figures side by side in each display currency, and the rates it
# actually got converting between currencies.
class CurrencyViewsController < ApplicationController
  include Periodable

  def comparison
    display_currencies = Family::DisplayCurrencies.new(Current.family)
    @comparison = Family::CurrencyComparison.new(Current.family, user: Current.user, period: @period, currencies: display_currencies.codes)
    @rates_loading = display_currencies.missing_rates?
    display_currencies.enqueue_rate_import if @rates_loading
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("currency_views.title"), nil ] ]
  end

  def conversions
    # Conversions are rare, so a month says little: without a choice, all time.
    @period = Period.from_key("all_time") if params[:period].blank? && params[:start_date].blank?
    @rates = Family::ConversionRates.new(Current.family, user: Current.user, period: @period)
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("currency_views.title"), currency_views_path ], [ t("currency_views.tabs.conversions"), nil ] ]
  end

  def refresh_rates
    ImportDisplayCurrencyRatesJob.perform_later(Current.family)
    redirect_back_or_to currency_views_path, notice: t("currency_views.refresh_rates.started")
  end
end

# The Charts page at three levels of detail: overview, categories, one category.
class AnalyticsController < ApplicationController
  before_action :set_window

  def show
    @overview = Analytics::Overview.new(
      income_statement: income_statement,
      balance_sheet: Current.family.balance_sheet(user: Current.user),
      window: @window
    )
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("analytics.title"), nil ] ]
  end

  def categories
    @categories = Analytics::Categories.new(income_statement: income_statement, window: @window)
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("analytics.title"), analytics_path ], [ t("analytics.tabs.categories"), nil ] ]
  end

  def category
    category = params[:id] == Category::UNCATEGORIZED_FILTER_VALUE ? Category.uncategorized : Current.family.categories.find(params[:id])
    @detail = Analytics::CategoryDetail.new(category: category, income_statement: income_statement, window: @window)
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("analytics.title"), analytics_path(months: @window.months) ],
      [ t("analytics.tabs.categories"), categories_analytics_path(months: @window.months) ],
      [ category.display_name, nil ]
    ]
  end

  private
    def set_window
      @window = Analytics::Window.new(months: Analytics.months_param(params[:months]))
    end

    def income_statement
      Current.family.income_statement(user: Current.user)
    end
end

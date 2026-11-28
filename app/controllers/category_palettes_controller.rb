# Recolors the family's categories in the chart palette (Family::CategoryPalette).
class CategoryPalettesController < ApplicationController
  before_action :require_admin!

  def create
    if Current.family.categories_locked?
      redirect_to categories_path, alert: t(".locked")
    else
      count = Family::CategoryPalette.new(Current.family).apply!
      redirect_to categories_path, notice: t(".success", count: count)
    end
  end
end

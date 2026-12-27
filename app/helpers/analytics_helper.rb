module AnalyticsHelper
  # Spending that grows is bad news, income that grows is good news.
  def analytics_trend_tone(trend, good:)
    return "text-secondary" if trend.nil? || trend.direction == :flat

    trend.direction == good ? "text-success" : "text-destructive"
  end

  def analytics_trend_text(trend, currency)
    return t("analytics.trend.unknown") if trend.nil?
    return t("analytics.trend.flat") if trend.direction == :flat

    t("analytics.trend.#{trend.direction}", amount: format_money(Money.new(trend.change.abs, currency)))
  end

  # "+12.0 %", or "new" for a category without spending in the months before.
  def analytics_change(row)
    return tag.span(t("analytics.categories.new"), class: "text-secondary") if row.change_percent.nil?

    sign = "+" if row.change.positive?
    tag.span("#{sign}#{currency_percent(row.change_percent)}", class: currency_sign_tone(-row.change))
  end

  def analytics_category_path_for(category, months:)
    category_analytics_path(category.id || Category::UNCATEGORIZED_FILTER_VALUE, months: months)
  end
end

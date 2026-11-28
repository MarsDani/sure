module CurrencyViewsHelper
  COMPARISON_METRICS = %i[net_worth net_worth_start net_worth_change net_worth_change_percent income expenses savings savings_rate].freeze
  PERCENT_METRICS = %i[net_worth_change_percent savings_rate].freeze
  SIGNED_METRICS = %i[net_worth_change net_worth_change_percent savings savings_rate].freeze

  def currency_comparison_value(row, metric)
    value = row.public_send(metric)
    return "—" if value.nil?

    PERCENT_METRICS.include?(metric) ? currency_percent(value) : format_money(Money.new(value, row.currency))
  end

  def currency_comparison_tone(row, metric)
    return "text-primary" unless SIGNED_METRICS.include?(metric)

    currency_sign_tone(row.public_send(metric))
  end

  # Positive is good: more money, a better rate.
  def currency_sign_tone(value)
    return "text-primary" if value.nil? || value.zero?

    value.positive? ? "text-success" : "text-destructive"
  end

  def currency_percent(value)
    number_to_percentage(value, precision: 1, format: "%n %")
  end

  # Rates span orders of magnitude (1 RUB is 0.01 EUR, 1 EUR is 100 RUB), so
  # significant digits rather than decimal places.
  def conversion_rate(value)
    return "—" if value.nil?

    number_with_precision(value, precision: 5, significant: true, strip_insignificant_zeros: true, delimiter: " ")
  end

  # "1 RUB = 0.0105 EUR · 1 EUR = 95.2 RUB"
  def conversion_rate_pair(from, to, rate)
    return "—" if rate.nil? || !rate.positive?

    "1 #{from} = #{conversion_rate(rate)} #{to} · 1 #{to} = #{conversion_rate(1 / rate)} #{from}"
  end

  # Loss against the market reads as a negative number, gain as positive.
  def conversion_loss(value)
    return "—" if value.nil?

    currency_percent(-value)
  end

  # "RUB → TRY → EUR"
  def conversion_route(route)
    [ route.from, *route.via, route.to ].join(" → ")
  end

  def conversion_dates(pair)
    return l(pair.first_date, format: :long) if pair.first_date == pair.last_date

    "#{l(pair.first_date, format: :long)} – #{l(pair.last_date, format: :long)}"
  end
end

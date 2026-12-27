module WatchedSecuritiesHelper
  FIT_TONES = { good: "text-success", partial: "text-warning", poor: "text-destructive", unknown: "text-secondary" }.freeze

  def watched_figure(value)
    value ? currency_percent(value) : "—"
  end

  def watched_return(value)
    return "—" if value.nil?

    tag.span("#{"+" if value.positive?}#{currency_percent(value)}", class: currency_sign_tone(value))
  end

  def profile_fit(profile, performance)
    fit = profile.fit(performance)
    tag.span(t("watched_securities.fit.#{fit}"), class: class_names("font-medium", FIT_TONES.fetch(fit)))
  end
end

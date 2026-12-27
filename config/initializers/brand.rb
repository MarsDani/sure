Rails.application.configure do
  # This fork ships unbranded: without PRODUCT_NAME it calls itself "Финансы".
  # Only PRODUCT_NAME=Sure brings back upstream's name, links and community
  # entry points. The test suite keeps upstream's name, because upstream's
  # tests assert its wording.
  default_name = Rails.env.test? ? "Sure" : "Финансы"
  config.x.product_name = ENV.fetch("PRODUCT_NAME", "").strip.presence || default_name
  config.x.brand_name = ENV.fetch("BRAND_NAME", "").strip

  config.x.white_label = config.x.product_name != "Sure"

  # Claude only, statements only: see PersonalEdition. The test suite covers
  # upstream's integrations, so there it starts off.
  personal_default = Rails.env.test? ? "false" : "true"
  config.x.personal_edition = !%w[0 false no off].include?((ENV["PERSONAL_EDITION"].presence || personal_default).strip.downcase)
end

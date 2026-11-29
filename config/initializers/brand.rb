Rails.application.configure do
  # This fork ships unbranded: without PRODUCT_NAME it calls itself "Финансы".
  # Only PRODUCT_NAME=Sure brings back upstream's name, links and community
  # entry points. The test suite keeps upstream's name, because upstream's
  # tests assert its wording.
  default_name = Rails.env.test? ? "Sure" : "Финансы"
  config.x.product_name = ENV.fetch("PRODUCT_NAME", "").strip.presence || default_name
  config.x.brand_name = ENV.fetch("BRAND_NAME", "").strip

  config.x.white_label = config.x.product_name != "Sure"
end

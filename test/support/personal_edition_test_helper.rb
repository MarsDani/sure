module PersonalEditionTestHelper
  # The suite runs with upstream's integrations on (config/initializers/brand.rb).
  def with_personal_edition
    original = Rails.configuration.x.personal_edition
    Rails.configuration.x.personal_edition = true
    yield
  ensure
    Rails.configuration.x.personal_edition = original
  end
end

require "test_helper"

class WhiteLabelPagesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
  end

  test "an unbranded instance has no upstream changelog or feedback page" do
    with_brand(product_name: "Финансы", white_label: true) do
      get changelog_path
      assert_redirected_to root_path

      get feedback_path
      assert_redirected_to root_path
    end
  end

  test "an unbranded instance leaves them out of the settings menu" do
    with_brand(product_name: "Финансы", white_label: true) do
      get settings_preferences_path

      assert_response :ok
      assert_select "a[href=?]", changelog_path, count: 0
      assert_select "a[href=?]", feedback_path, count: 0
    end
  end

  private
    def with_brand(product_name:, white_label:)
      config = Rails.configuration.x
      original = [ config.product_name, config.white_label ]
      config.product_name = product_name
      config.white_label = white_label
      yield
    ensure
      config.product_name, config.white_label = original
    end
end

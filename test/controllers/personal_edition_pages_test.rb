require "test_helper"

class PersonalEditionPagesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
  end

  test "the menu lists only the personal sections" do
    with_personal_edition do
      get root_path

      assert_response :ok
      [ accounts_path, analytics_path, statements_path, transactions_path, plan_path, currency_views_path, portfolio_path ].each do |path|
        assert_select "nav a[href=?]", path
      end
      assert_select "nav a[href=?]", reports_path, count: 0
      assert_select "nav a[href=?]", bills_path, count: 0
    end
  end

  test "every section opens" do
    with_personal_edition do
      [ accounts_path, analytics_path, categories_analytics_path, statements_path, transactions_path, plan_path, bills_path, goals_path,
        currency_views_path, transfer_chains_path, portfolio_path, watchlist_path, reports_path, new_account_path ].each do |path|
        get path
        assert_response :ok, path
      end
    end
  end

  test "connection pages lead back home" do
    with_personal_edition do
      get settings_providers_path
      assert_redirected_to root_path

      get settings_mcp_path
      assert_redirected_to root_path
    end
  end

  test "settings keep the administrator's pages and drop the integrations" do
    with_personal_edition do
      get settings_preferences_path

      assert_response :ok
      assert_select "a[href=?]", imports_path
      assert_select "a[href=?]", settings_llm_usage_path
      assert_select "a[href=?]", settings_providers_path, count: 0
      assert_select "a[href=?]", settings_api_keys_path, count: 0
      assert_select "input[name=?]", "user[preview_features_enabled]", count: 0
    end
  end

  test "self-hosting settings offer Claude and no other AI" do
    sign_in users(:sure_support_staff)

    with_self_hosting do
      with_personal_edition do
        get settings_hosting_path

        assert_response :ok
        assert_select "input[name=?]", "setting[anthropic_access_token]"
        assert_select "input[name=?]", "setting[openai_access_token]", count: 0
        assert_select "select[name=?]", "family[assistant_type]", count: 0
        assert_select "select[name=?]", "family[categorization_provider]", count: 0
      end
    end
  end

  test "outside a personal edition the pages stay as they were" do
    get settings_preferences_path

    assert_select "a[href=?]", settings_providers_path
  end
end

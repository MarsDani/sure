require "test_helper"

class PersonalEditionTest < ActiveSupport::TestCase
  test "only Claude is built, whatever other credentials are configured" do
    Setting.stubs(:llm_provider).returns("openai") # what a choice saved earlier would say

    with_env_overrides("OPENAI_ACCESS_TOKEN" => "openai-key", "JEV_API_KEY" => "jev-key", "ANTHROPIC_API_KEY" => "claude-key") do
      with_personal_edition do
        assert_nil Provider::Registry.get_provider(:openai)
        assert_nil Provider::Registry.get_provider(:jev)
        assert_instance_of Provider::Anthropic, Provider::Registry.preferred_llm_provider
        assert_not Provider::Openai.configured?
        assert_not Provider::Jev.configured?
      end
    end
  end

  test "every AI route goes to Claude" do
    with_env_overrides("OPENAI_ACCESS_TOKEN" => "openai-key", "ANTHROPIC_API_KEY" => "claude-key", "LLM_PROVIDER" => "openai") do
      with_personal_edition do
        config = Ai::LegacyEnvConfig.build

        assert_equal [ "anthropic" ], config.endpoints.map(&:name)
        assert_equal [ "anthropic" ], config.routes.values.flatten.map { |route| route.model.endpoint.name }.uniq
        assert_includes config.routes.keys, :match_transfers
        assert_nil config.vector_store_backend
      end
    end
  end

  test "a family set up for another assistant or classifier uses Claude" do
    family = families(:dylan_family)
    family.update!(assistant_type: "external", categorization_provider: "jev")

    with_personal_edition do
      assert_equal "builtin", family.effective_assistant_type
      assert_equal "llm", family.effective_categorization_provider
    end
  end

  test "no bank connection is offered" do
    with_personal_edition do
      assert_empty Provider::Factory.connection_configs_for_account_type(account_type: "Depository", family: families(:dylan_family))
    end
  end

  test "connection controllers are retired, removing an old connection is not" do
    with_personal_edition do
      assert PersonalEdition.retired?("wise_items", "new")
      assert PersonalEdition.retired?("settings/providers", "show")
      assert_not PersonalEdition.retired?("wise_items", "destroy")
      assert_not PersonalEdition.retired?("transactions", "index")
      assert_not PersonalEdition.retired?("watched_securities", "index")
    end

    assert_not PersonalEdition.retired?("wise_items", "new")
  end
end

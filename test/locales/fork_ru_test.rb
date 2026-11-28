require "test_helper"
require "yaml"

class ForkRuLocaleTest < ActiveSupport::TestCase
  FORK_FILE = Rails.root.join("config/locales/fork/ru.yml")

  test "fork translations load for the Russian locale" do
    assert_equal "Настроить", I18n.t("pages.dashboard.customize.start", locale: :ru)
  end

  test "fork plurals use Russian forms" do
    assert_equal "1 правило", I18n.t("rules.group.rules_count", count: 1, locale: :ru)
    assert_equal "3 правила", I18n.t("rules.group.rules_count", count: 3, locale: :ru)
    assert_equal "5 правил", I18n.t("rules.group.rules_count", count: 5, locale: :ru)
  end

  test "every fork key exists in English with the same placeholders" do
    fork_leaves.each do |key, value|
      english = I18n.t(key, locale: :en, default: nil)
      assert_not_nil english, "#{key} has no English source; drop it from #{FORK_FILE.basename}"

      if value.is_a?(Hash)
        allowed = english.values.flat_map { |v| placeholders(v) }.to_set << "%{count}"
        value.each do |form, text|
          assert placeholders(text).to_set.subset?(allowed), "#{key}.#{form} uses a placeholder English lacks"
        end
      else
        assert_equal placeholders(english).sort, placeholders(value).sort, "placeholders differ for #{key}"
      end
    end
  end

  private
    def fork_leaves(node = YAML.load_file(FORK_FILE).fetch("ru"), prefix = nil)
      node.each_with_object({}) do |(key, value), leaves|
        path = [ prefix, key ].compact.join(".")
        if value.is_a?(Hash) && !plural_forms?(value)
          leaves.merge!(fork_leaves(value, path))
        else
          leaves[path] = value
        end
      end
    end

    def plural_forms?(hash)
      hash.keys.all? { |k| %w[zero one few many other].include?(k) }
    end

    def placeholders(text)
      text.to_s.scan(/%\{\w+\}/)
    end
end

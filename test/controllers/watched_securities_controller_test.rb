require "test_helper"

class WatchedSecuritiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
  end

  test "lists watched securities under each profile" do
    @family.watched_securities.create!(security: securities(:aapl))

    get watchlist_path

    assert_response :ok
    assert_match "AAPL", response.body
    InvestmentProfile::KEYS.each { |key| assert_select "a[href=?]", new_chat_path(topic: "watchlist", profile: key) }
  end

  test "adds a security once and loads its prices" do
    assert_enqueued_with(job: ImportWatchedSecurityPricesJob, args: [ @family ]) do
      post watchlist_path, params: { watched_security: { ticker: "AAPL|XNAS|" } }
    end
    post watchlist_path, params: { watched_security: { ticker: "AAPL|XNAS|" } }

    assert_equal [ securities(:aapl) ], @family.watched_securities.map(&:security)
  end

  test "a blank pick adds nothing" do
    assert_no_difference -> { WatchedSecurity.count } do
      post watchlist_path, params: { watched_security: { ticker: "" } }
    end
    assert_redirected_to watchlist_path
  end

  test "removes only the family's own" do
    mine = @family.watched_securities.create!(security: securities(:aapl))
    theirs = families(:empty).watched_securities.create!(security: securities(:aapl))

    delete watched_security_path(mine)
    assert_redirected_to watchlist_path
    delete watched_security_path(theirs)
    assert_response :not_found

    assert_equal [ theirs ], WatchedSecurity.all.to_a
  end

  test "asking Claude fills in a question for the profile" do
    @user.update!(ai_enabled: true)

    get new_chat_path(topic: "watchlist", profile: "aggressive")

    assert_response :ok
    assert_match I18n.t("watched_securities.profiles.aggressive.name"), response.body
  end
end

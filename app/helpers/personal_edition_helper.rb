module PersonalEditionHelper
  # The whole menu of a personal edition: accounts, charts and history first,
  # then what is planned, and what the money does across currencies and markets.
  def personal_nav_items(assistant_enabled:)
    [
      personal_nav_item(:overview, root_path, "layout-dashboard"),
      personal_nav_item(:accounts, accounts_path, "wallet", desktop_only: true),
      personal_nav_item(:analytics, analytics_path, "chart-line"),
      personal_nav_item(:statements, statements_path, "file-up"),
      personal_nav_item(:transactions, transactions_path, "list"),
      personal_nav_item(:plan, plan_path, "target", also: [ budgets_path, goals_path, bills_path ]),
      personal_nav_item(:currencies, currency_views_path, "arrow-left-right", also: [ transfer_chains_path ]),
      personal_nav_item(:investments, portfolio_path, "trending-up", also: [ watchlist_path ]),
      ({ name: t("layouts.application.nav.assistant"), path: chats_path, icon: "icon-assistant", icon_custom: true, active: page_active?(chats_path), mobile_only: true } if assistant_enabled)
    ].compact
  end

  # The "Preview" badge. A personal edition has every feature on, so there is
  # nothing left to call a preview.
  def preview_pill(**options)
    return if personal_edition?

    render DS::Pill.new(label: t("shared.preview"), **options)
  end

  private
    def personal_nav_item(key, path, icon, also: [], **options)
      {
        name: t("personal_edition.nav.#{key}"),
        path: path,
        icon: icon,
        icon_custom: false,
        active: [ path, *also ].any? { |candidate| page_active?(candidate) },
        **options
      }
    end
end

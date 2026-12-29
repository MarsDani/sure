module StatementsHelper
  SECTION_ICONS = { "depository" => "wallet", "credit_card" => "credit-card", "loan" => "landmark" }.freeze

  def statement_section_icon(section)
    SECTION_ICONS.fetch(section.kind)
  end

  def statement_period(statement)
    [ statement.period_start_on, statement.period_end_on ].compact.map { |date| statement_date(date) }.join(" – ")
  end

  # The way the page's language writes dates: these are compared with the
  # bank's own paper, where 12-28-2026 only puzzles.
  def statement_date(date)
    l(date, format: :default)
  end

  def statement_section_choices(section, inbox)
    accounts = inbox.accounts_for(section).map { |account| [ "#{account.name} · #{format_money(Money.new(account.balance.to_d, account.currency))}", account.id ] }

    grouped_options_for_select(
      {
        t("statements.section.choices.accounts") => accounts,
        t("statements.section.choices.other") => [
          ([ t("statements.section.choices.main", account: section.main_section.name), StatementInbox::MAIN_ACCOUNT ] if section.auxiliary? && section.main_section),
          [ t("statements.section.choices.new"), StatementInbox::NEW_ACCOUNT ],
          [ t("statements.section.choices.skip"), StatementInbox::IGNORED ]
        ].compact
      }.reject { |_label, options| options.empty? },
      statement_section_target(section)
    )
  end

  def statement_section_target(section)
    return StatementInbox::IGNORED if section.ignored?
    return StatementInbox::MAIN_ACCOUNT if section.joined?

    section.account_id || StatementInbox::NEW_ACCOUNT
  end

  # Why this account was picked, so a suggestion can be judged at a glance.
  def statement_section_reason(section)
    t("statements.section.reasons.#{section.match_reason}", count: section.match_count)
  end

  def statement_removal_confirm
    CustomConfirm.new(
      title: t("statements.confirmation.remove_confirm.title"),
      body: t("statements.confirmation.remove_confirm.body"),
      btn_text: t("statements.confirmation.remove_confirm.button"),
      destructive: true
    )
  end

  def statement_undo_confirm
    CustomConfirm.new(
      title: t("statements.history.undo_confirm.title"),
      body: t("statements.history.undo_confirm.body"),
      btn_text: t("statements.history.undo"),
      destructive: true
    )
  end

  def statement_outcome(statement)
    outcome = statement.statement_import.outcome
    [
      t("statements.outcome.added", count: outcome.fetch("added", 0)),
      (t("statements.outcome.recorded", count: outcome["recorded"]) if outcome["recorded"].to_i.positive?),
      (t("statements.outcome.linked", count: outcome["linked"]) if outcome["linked"].to_i.positive?)
    ].compact.join(" · ")
  end
end

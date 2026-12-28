# Loads a statement that StatementReader understood: every account in it at
# once, so that transfers between them are paired on the spot and one click
# takes the whole file back.
class StatementImport < Import
  AlreadyLoadedError = Class.new(StandardError)
  # A model call names categories for this many operations at a time.
  CATEGORIZE_BATCH = 25

  class << self
    # @param user [User] owns the accounts the statement brings
    def start!(statement, user:)
      import = statement.with_lock do
        existing = statement.statement_import
        raise AlreadyLoadedError if existing && !(existing.pending? || existing.failed?)

        (existing || statement.family.imports.build(type: name, account_statement: statement)).tap do |record|
          record.assign_attributes(status: :pending, error: nil, summary: { "owner_id" => user.id })
          record.rows_count = statement.sections.reject(&:ignored?).sum { |section| section.rows.size }
          record.save!
        end
      end

      import.publish_later
      import
    end
  end

  def requires_csv_workflow? = false
  def column_keys = []
  def uploaded? = true
  def configured? = true
  def cleaned? = true

  def publishable?
    account_statement.present? && sections.any?
  end

  def dry_run
    { transactions: rows_count }
  end

  def sections
    account_statement.sections.reject(&:ignored?)
  end

  # What came of the file: operations added, already on the accounts, and
  # transfers recognized.
  def outcome
    summary.slice("added", "recorded", "linked", "unsure").transform_values(&:to_i)
  end

  def publish
    super
    categorize_the_rest if complete?
  end

  def import!
    transaction do
      # Files confirmed together load side by side, and both could pair the same
      # two operations.
      family.lock!("FOR NO KEY UPDATE")

      ledgers = sections.map { |section| Ledger.new(self, section).tap(&:write) }
      remember_numbers
      linker = TransferLinker.new(family, period: account_statement.period_start_on..account_statement.period_end_on)
      linker.link
      link_statement(ledgers.map(&:account))

      update!(
        summary: summary.merge(
          "added" => ledgers.sum(&:added),
          "recorded" => ledgers.sum(&:recorded),
          "linked" => linker.confirmed,
          "unsure" => linker.unsure,
          "openings" => ledgers.filter_map(&:previous_opening).to_h
        )
      )
    end
  end

  def owner
    family.users.find_by(id: summary["owner_id"])
  end

  private
    def remember_numbers
      account_statement.sections.each do |section|
        family.bank_account_numbers
          .find_or_initialize_by(bank_key: account_statement.bank_key, number: section.number, currency: section.currency)
          .update!(account: section.ignored? ? nil : section.account)
      end
    end

    # A file about one account belongs on that account's page too.
    def link_statement(accounts)
      account_statement.link_to_account!(accounts.first) if account_statement.sections.one? && accounts.one?
    end

    def categorize_the_rest
      return unless Ai.available?(:categorize, family: family)

      left = Transaction.joins(:entry).where(entries: { import_id: id }, category_id: nil, kind: "standard")
      left.pluck(:id).each_slice(CATEGORIZE_BATCH) do |ids|
        AutoCategorizeJob.perform_later(family, transaction_ids: ids)
      end
    end

    # Marks this file left on operations it did not create, and the starting
    # balances it moved.
    def revert_derived_state!
      Entry.reconciled_by_statement(account_statement).update_all(reconciled_at: nil, reconciled_by_statement_id: nil) if account_statement
      account_statement&.unlink! if account_statement&.account

      summary.fetch("openings", {}).each do |account_id, (balance, date)|
        account = family.accounts.find_by(id: account_id)
        Account::OpeningBalanceManager.new(account).set_opening_balance(balance: balance.to_d, date: Date.iso8601(date)) if account
      end
    end
end

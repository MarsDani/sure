# Puts every operation the user has not categorized by hand where it belongs:
# known shops by name, then what the bank's statement said it was, and the rest
# is left to Claude. Works on old operations as well as new ones, and running
# it again changes nothing that is already right.
class Family::Recategorizer
  CLAUDE_BATCH = 25
  # Claude leaves blank what it can't tell. Asking again soon gets no other answer.
  ASK_AGAIN_AFTER = 30.days
  ASKED_ON = "category_asked_on"

  attr_reader :family

  def initialize(family)
    @family = family
    @directory = Category::Directory.new(family)
  end

  # @return [Integer] how many operations got another category right away
  def run
    changed = assign_known
    ask_claude
    changed
  end

  private
    attr_reader :directory

    def assign_known
      choices.group_by(&:last).sum do |key, rows|
        category = directory.fetch(key)
        ids = rows.map(&:first)

        # A category chosen by hand meanwhile stays: the scope is checked again
        # under each row's lock.
        Transaction.reassign_category!(automatic.where(id: ids).where("transactions.category_id IS DISTINCT FROM ?", category.id), category.id) do |updated|
          Transaction.where(id: updated).update_all("locked_attributes = locked_attributes - 'category_id'")
        end
      end
    end

    # [ transaction id, category key ] of every operation that is recognized.
    def choices
      automatic.joins(:entry)
        .pluck("transactions.id", "transactions.category_id", "entries.name", "entries.notes", "entries.account_id", "entries.date", "entries.amount")
        .filter_map do |id, category_id, name, notes, account_id, date, amount|
          # A shop's name overrules an earlier guess. The bank's own category
          # is coarser, so it only fills a blank.
          operation = [ account_id, date, amount ]
          key = Category::KnownMerchants.key_for(name, notes) || statement_merchants[operation]
          key ||= statement_keys[operation] if category_id.nil?
          [ id, key ] if key
        end
    end

    # Everything whose category isn't the user's own choice or a rule's.
    def automatic
      Transaction.without_user_category_lock
        .where(id: family_transactions)
        .where.not(kind: Transaction::UNCATEGORIZED_EXCLUDED_KINDS)
        .where.not(Transaction.category_from_sql("rule"))
    end

    def family_transactions
      Entry.where(account_id: family.accounts.select(:id), entryable_type: "Transaction").select(:entryable_id)
    end

    # An operation recorded before its statement was loaded keeps the name it
    # had, which may lack the purpose the statement gives.
    def statement_merchants
      @statement_merchants ||= agreed_keys { |row| Category::KnownMerchants.key_for(row["name"], row["details"]) }
    end

    # The bank's own category, or the one its merchant code stands for.
    def statement_keys
      @statement_keys ||= agreed_keys { |row| row["category_key"] }
    end

    # The block's answer for each operation of the statements. Operations of
    # one day and sum that get different answers get none.
    def agreed_keys
      statement_rows.group_by(&:first).filter_map do |operation, found|
        keys = found.map { |_operation, row| yield(row) }.uniq
        [ operation, keys.first ] if keys.one? && keys.first
      end.to_h
    end

    def statement_rows
      @statement_rows ||= StatementSection.where(account_id: family.accounts.select(:id)).pluck(:account_id, :rows)
        .flat_map { |account_id, rows| rows.map { |row| [ [ account_id, Date.iso8601(row["date"]), -row["amount"].to_d ], row ] } }
    end

    def ask_claude
      return unless Ai.available?(:categorize, family: family)

      directory.complete!
      ids = automatic.where(category_id: nil, kind: "standard")
        .where("transactions.extra ->> :key IS NULL OR transactions.extra ->> :key < :since", key: ASKED_ON, since: ASK_AGAIN_AFTER.ago.to_date.iso8601)
        .pluck(:id)

      ids.each_slice(CLAUDE_BATCH) do |batch|
        Transaction.where(id: batch).update_all([ "extra = extra || ?::jsonb", { ASKED_ON => Date.current.iso8601 }.to_json ])
        AutoCategorizeJob.perform_later(family, transaction_ids: batch)
      end
    end
end

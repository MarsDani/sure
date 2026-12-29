# Writes one of the user's accounts from a statement: creates it if need be,
# adds the operations it doesn't have yet and leaves it with the bank's
# balance. Several accounts of the bank may go to it; `section` is the one that
# stands for them.
class StatementImport::Ledger
  # Another source may date the same operation by its processing day.
  MATCH_WINDOW = 3.days

  attr_reader :import, :section, :group, :added, :recorded, :previous_opening, :reclassified

  def initialize(import, section, group = [ section ])
    @import = import
    @section = section
    @group = group
    @added = @recorded = 0
    @reclassified = []
  end

  def account = section.account

  def write
    if section.new_account?
      open_account
      add(outside_operations)
    else
      share_account
      known_on = balance_known_on
      fresh, matched = compare
      add(fresh)
      mark_recorded(matched)
      settle_balance(fresh, known_on)
    end
  end

  private
    delegate :family, to: :import

    def open_account
      raise ArgumentError, "#{section.name} needs a balance" if section.needs_balance?

      balance = section.final_balance
      account = family.accounts.create!(
        name: section.name,
        balance: balance,
        cash_balance: balance,
        currency: section.currency,
        institution_name: import.account_statement.bank_name,
        owner: import.owner,
        accountable: accountable,
        import: import
      )
      first_day = [ period.begin, operations.map(&:date).min ].compact.min
      set_opening(account, balance - balance_change(outside_operations), first_day.prev_day)
      section.update!(account: account)
      share_account
    end

    def share_account
      group.each { |other| other.update!(account: section.account) unless other == section }
    end

    def operations
      @operations ||= group.flat_map(&:operations)
    end

    # Money moved between the accounts written together. On one account it
    # neither comes nor goes.
    # @return [Array<Array(Row, Row)>]
    def internal
      @internal ||= begin
        own = group.flat_map { |member| member.operations.select { |row| row.channel == "own" }.map { |row| [ member, row ] } }
        incoming, outgoing = own.partition { |_member, row| row.amount.positive? }

        outgoing.filter_map do |member, row|
          index = incoming.index { |other, candidate| other != member && candidate.amount == -row.amount && candidate.date == row.date }
          [ row, incoming.delete_at(index).last ] if index
        end
      end
    end

    def outside_operations
      @outside_operations ||= operations - internal.flatten
    end

    def balance_change(rows)
      total = rows.sum(BigDecimal("0"), &:amount)
      section.debt? ? -total : total
    end

    def closing_balance
      return unless group.all?(&:closing_balance)

      group.sum(BigDecimal("0"), &:closing_balance) * (section.debt? ? -1 : 1)
    end

    def accountable
      type = Accountable.from_type(StatementSection::ACCOUNTABLE_TYPES.fetch(section.kind))
      section.loan? ? type.new(start_date: section.opened_on) : type.new
    end

    # An operation is on the account when one of the same day and amount is.
    # Each recorded one answers for a single operation of the file, so two equal
    # coffees on one day stay two. Entries from elsewhere get a second look a few
    # days around, but only inside the file's period: an equal payment just
    # before it belongs to the previous statement.
    #
    # Of an internal movement only what is there already counts: if one side
    # is, the other joins it, and otherwise neither is needed.
    def compare
      pool = candidates.group_by { |entry| [ entry.amount, entry.currency ] }
      matched = {}

      [ outside_operations, internal.flatten ].each do |rows|
        [ method(:same_day), method(:about_same_day) ].each do |rule|
          rows.each do |row|
            next if matched.key?(row)

            options = pool.fetch([ -row.amount, section.currency ], [])
            found = rule.call(options, row)
            matched[row] = options.delete(found) if found
          end
        end
      end

      halves = internal.select { |pair| pair.one? { |row| matched.key?(row) } }.flatten
      [ (outside_operations + halves).reject { |row| matched.key?(row) }, matched ]
    end

    def same_day(entries, row)
      same = entries.select { |entry| entry.date == row.date }
      same.find { |entry| row.reference && statement_data(entry)["reference"] == row.reference } || same.first
    end

    def about_same_day(entries, row)
      entries
        .select { |entry| !from_statement?(entry) && (entry.date - row.date).abs <= MATCH_WINDOW.in_days && period.cover?(entry.date) }
        .min_by { |entry| (entry.date - row.date).abs }
    end

    def candidates
      account.entries
        .where(entryable_type: "Transaction", parent_entry_id: nil, date: (period.begin - MATCH_WINDOW)..(period.end + MATCH_WINDOW))
        .includes(:entryable)
        .order(:date, :created_at)
        .to_a
    end

    # Written by this importer, so its dates are the bank's operation dates.
    def from_statement?(entry)
      statement_data(entry).key?("date")
    end

    def statement_data(entry)
      entry.entryable.extra.to_h.fetch("statement", {})
    end

    def period
      group.map(&:period_start_on).min..group.map(&:period_end_on).max
    end

    def add(rows)
      now = Time.current
      transactions = rows.map do |row|
        Transaction.new(
          category: categories[row.category_key],
          kind: StatementReader::Row::OWN_CHANNELS.include?(row.channel) ? "funds_movement" : "standard",
          extra: { "statement" => facts(row) },
          entry: Entry.new(
            account: account,
            date: row.date,
            amount: -row.amount,
            currency: section.currency,
            name: row.name.truncate(250),
            notes: row.details.presence&.then { |details| details if details != row.name },
            import: import,
            import_locked: true,
            reconciled_at: now,
            reconciled_by_statement_id: import.account_statement_id
          )
        )
      end

      Transaction.import!(transactions, recursive: true) if transactions.any?
      @added = transactions.size
    end

    # What pairing transfers needs, kept with the operation so a statement
    # loaded next month can still find its other side.
    def facts(row)
      row.to_h.slice("date", "time", "reference", "channel", "foreign_amount", "group", "fee")
    end

    def mark_recorded(matched)
      matched.each do |row, entry|
        entry.entryable.update_columns(extra: entry.entryable.extra.to_h.merge("statement" => statement_data(entry).merge(facts(row).except("date"))))
      end
      reclassify(internal.flatten.filter_map { |row| matched[row] })
      Entry.where(id: matched.values.map(&:id), reconciled_at: nil)
        .update_all(reconciled_at: Time.current, reconciled_by_statement_id: import.account_statement_id)
      @recorded = matched.size
    end

    # A movement within the account was no spending or income after all.
    def reclassify(entries)
      ids = entries.reject(&:user_modified?).map(&:entryable_id)
      @reclassified = Transaction.where(id: ids, kind: "standard").pluck(:id)
      Transaction.where(id: @reclassified).update_all(kind: "funds_movement")
    end

    def categories
      @categories ||= begin
        by_name = family.categories.index_by { |category| category.name.downcase }
        Hash.new do |found, key|
          found[key] = key && LanguagesHelper::SUPPORTED_LOCALES.lazy
            .filter_map { |locale| by_name[I18n.t("models.category.defaults.#{key}", locale: locale).downcase] }.first
        end
      end
    end

    # The bank's closing figure settles the balance. Without one, operations
    # from before the day the account's balance was last known are already part
    # of that balance, so they move its starting point instead.
    def settle_balance(fresh, known_on)
      counted_until = open_before_first_entry

      if closing_balance
        missing = closing_balance - balance_on(period.end)
        return if missing.zero?

        # A starting balance alone was only ever an estimate, so it gives way.
        # A balance entered later is a fact of its own; the bank's follows it.
        if known_on
          set_opening(account, opening.opening_balance + missing, opening.opening_date)
        else
          record_balance(closing_balance, period.end)
        end
      elsif known_on
        earlier = fresh.select { |row| row.date <= known_on && (counted_until.nil? || row.date > counted_until) }.sum(BigDecimal("0"), &:amount)
        shift = section.debt? ? -earlier : earlier
        set_opening(account, opening.opening_balance - shift, opening.opening_date) unless shift.zero?
      end
    end

    # The day up to which the account's balance already told the truth. Nil when
    # a balance entered later fixes it anyway.
    def balance_known_on
      return if account.entries.where(entryable_type: "Valuation").where.not(entryable_id: account.valuations.opening_anchor.select(:id)).exists?

      loaded = StatementSection.joins(account_statement: :statement_import)
        .where(account_id: account.id, imports: { status: "complete" })
        .where.not(id: group.map(&:id))
        .maximum(:period_end_on)
      loaded || account.created_at.to_date
    end

    # Moves the starting balance ahead of everything now on the account, keeping
    # what the account held on the day it was given for.
    # @return [Date, nil] that day, when the balance was moved
    def open_before_first_entry
      oldest = account.entries.where(entryable_type: "Transaction").minimum(:date)
      return if oldest.nil? || !opening.has_opening_anchor? || opening.opening_date < oldest

      given_on = opening.opening_date
      already_counted = account.entries.where(entryable_type: "Transaction", parent_entry_id: nil, date: ..given_on).sum(:amount)
      set_opening(account, opening.opening_balance + (section.debt? ? -already_counted : already_counted), oldest.prev_day)
      given_on
    end

    def balance_on(date)
      anchor = account.entries.where(entryable_type: "Valuation", date: ..date).order(date: :desc, created_at: :desc).first
      moved = account.entries.where(entryable_type: "Transaction", parent_entry_id: nil, date: ..date)
      moved = moved.where("entries.date > ?", anchor.date) if anchor
      total = moved.sum(:amount)
      anchor&.amount.to_d + (section.debt? ? total : -total)
    end

    def record_balance(balance, date)
      result = Account::ReconciliationManager.new(account).reconcile_balance(balance: balance, date: date)
      raise result.error_message unless result.success?

      # Goes with the import when it is taken back, unless it was there before.
      account.entries.where(entryable_type: "Valuation", date: date).where("created_at >= ?", import.updated_at).update_all(import_id: import.id)
    end

    def opening
      Account::OpeningBalanceManager.new(account)
    end

    def set_opening(account, balance, date)
      manager = Account::OpeningBalanceManager.new(account)
      @previous_opening ||= [ account.id, [ manager.opening_balance.to_s, manager.opening_date.iso8601 ] ] if manager.has_opening_anchor?
      result = manager.set_opening_balance(balance: balance, date: date)
      raise result.error if result.error
    end
end

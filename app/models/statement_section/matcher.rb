# Finds the user's account for each account of a statement. Goes from proof to
# likelihood, and stops at likelihood: anything weaker is offered as a new
# account instead of a guess. Only a number seen before counts as settled; the
# rest is a suggestion the user confirms once.
class StatementSection::Matcher
  Match = Data.define(:decision, :account, :reason, :count) do
    def self.none = new(decision: "new_account", account: nil, reason: nil, count: 0)
  end

  # This many operations with the same day and amount are no coincidence.
  MIN_SHARED_OPERATIONS = 5

  # @param accounts [ActiveRecord::Relation<Account>] those the user may write to
  def initialize(statement, sections:, accounts:)
    @statement = statement
    @sections = sections
    @accounts = accounts.to_a
    @matches = {}
  end

  # @return [Hash{StatementSection => Match}]
  def matches
    by_number
    %i[by_operations by_contract_date by_digits by_elimination].each do |rule|
      open_sections.each { |section| assign(section, *send(rule, section)) }
    end
    open_sections.each { |section| @matches[section] = Match.none }
    @matches
  end

  private
    attr_reader :statement, :sections, :accounts

    def assign(section, account = nil, count = 0, reason = nil)
      return unless account

      @matches[section] = Match.new(decision: "existing", account: account, reason: reason, count: count)
    end

    def open_sections
      sections.reject { |section| @matches.key?(section) }
    end

    def by_number
      sections.each do |section|
        known = numbers[[ section.number, section.currency ]]
        next unless known

        if known.account_id.nil?
          @matches[section] = Match.new(decision: "ignored", account: nil, reason: "number", count: 0)
        elsif (account = accounts.find { |candidate| candidate.id == known.account_id })
          assign(section, account, 0, "number")
        end
      end
    end

    # The account already holds the same operations, entered by hand or loaded
    # from another file.
    def by_operations(section)
      wanted = section.operations.map { |row| [ row.date, -row.amount ] }.tally
      ranked = free_accounts(section).map do |account|
        held = recorded(account, section)
        [ account, wanted.sum { |key, count| [ count, held.fetch(key, 0) ].min } ]
      end.sort_by { |_account, shared| -shared }

      best, runner_up = ranked.first(2)
      return unless best && best.last >= MIN_SHARED_OPERATIONS && best.last >= 2 * runner_up.to_a.last.to_i

      [ *best, "operations" ]
    end

    def by_contract_date(section)
      return unless section.opened_on

      found = free_accounts(section).select do |account|
        account.accountable.try(:start_date) == section.opened_on ||
          account.name.include?(section.opened_on.strftime("%d.%m.%Y")) ||
          account.name.match?(/\b#{Regexp.escape(section.opened_on.strftime("%d.%m.%y"))}\b/)
      end
      [ found.first, 0, "contract_date" ] if found.one?
    end

    def by_digits(section)
      digits = section.name[/·(\d{4})/, 1]
      return unless digits

      found = free_accounts(section).select { |account| account.name.match?(/(?<!\d)#{digits}(?!\d)/) }
      [ found.first, 0, "digits" ] if found.one?
    end

    # The bank's only account of this kind and currency, on both sides.
    def by_elimination(section)
      return if section.loan?

      alike = sections.count { |other| other.kind == section.kind && other.currency == section.currency }
      found = free_accounts(section).select { |account| same_bank?(account) }
      [ found.first, 0, "only_one" ] if alike == 1 && found.one?
    end

    def free_accounts(section)
      taken = @matches.values.filter_map(&:account) + numbers.values.filter_map(&:account)
      (accounts - taken).select { |account| section.accepts?(account) }
    end

    def same_bank?(account)
      text = [ account.name, account.institution_name, account.institution_domain ].compact.join(" ")
      profile = AccountStatement::DocumentProfile
      profile.institution_key_for_account_text(text) == profile.institution_key_for_account_text(statement.bank_name)
    end

    def recorded(account, section)
      account.entries
        .where(entryable_type: "Transaction", parent_entry_id: nil, date: section.period_start_on..section.period_end_on)
        .group(:date, :amount)
        .count
    end

    def numbers
      @numbers ||= statement.family.bank_account_numbers.where(bank_key: statement.bank_key).includes(:account)
        .index_by { |known| [ known.number, known.currency ] }
    end
end

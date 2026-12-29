# Finds the user's account for each account of a statement. Goes from proof to
# likelihood, one rule at a time over all accounts, so that a likely match
# never takes an account a certain one needs. Only a number seen before counts
# as settled; the rest is a suggestion the user confirms once.
class StatementSection::Matcher
  Match = Data.define(:decision, :account, :reason, :count) do
    def self.none = new(decision: "new_account", account: nil, reason: nil, count: 0)
    def self.joined = new(decision: "joined", account: nil, reason: nil, count: 0)
  end

  RULES = %i[by_contract_date by_start_date by_digits by_name by_operations by_amount by_close_date by_misspelled_date by_wrong_year by_elimination].freeze

  # Equal operations are proof when there are several and they make up most of
  # what the file and the account could share. Money passed on from bank to
  # bank leaves a few equal sums on accounts that have nothing in common.
  MIN_SHARED_OPERATIONS = 5
  MIN_SHARED_PART = "0.5".to_d

  # A loan entered by hand may carry the day it was paid out instead.
  CLOSE_DATE_DAYS = 14
  # Around the same day of another year, which is the easiest slip to make.
  WRONG_YEAR_DAYS = 7
  # Entered by hand, a loan's sum is often rounded.
  AMOUNT_TOLERANCE = "0.01".to_d

  DATE_IN_NAME = /(?<!\d)(\d{1,2})[.\/-](\d{1,2})[.\/-](\d{4}|\d{2})(?!\d)/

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
    RULES.each do |rule|
      open_sections.each { |section| assign(section, *send(rule, section)) }
    end
    open_sections.each do |section|
      @matches[section] = section.auxiliary? && section.main_section ? Match.joined : Match.none
    end
    @matches
  end

  private
    attr_reader :statement, :sections, :accounts

    def assign(section, account = nil, reason = nil, count = 0)
      return unless account

      @matches[section] = Match.new(decision: "existing", account: account, reason: reason, count: count)
    end

    def open_sections
      sections.reject { |section| @matches.key?(section) }
    end

    def by_number
      sections.each do |section|
        known = numbers[[ statement.bank_key, section.number, section.currency ]]
        next unless known

        if known.account_id.nil?
          @matches[section] = Match.new(decision: "ignored", account: nil, reason: "number", count: 0)
        elsif (account = accounts.find { |candidate| candidate.id == known.account_id })
          assign(section, account, "number")
        end
      end
    end

    def by_contract_date(section)
      return unless section.opened_on

      sole(section, "contract_date") { |account| date_in_name(account) == section.opened_on }
    end

    def by_start_date(section)
      return unless section.opened_on

      sole(section, "contract_date") { |account| account.accountable.try(:start_date) == section.opened_on }
    end

    def by_digits(section)
      digits = section.name[/·(\d{4})/, 1]
      sole(section, "digits") { |account| account.name.match?(/(?<!\d)#{digits}(?!\d)/) } if digits
    end

    # What people call the account their pay arrives on.
    def by_name(section)
      return unless section.name.match?(/зарплат/i)

      sole(section, "name") { |account| account.name.match?(/зарплат|salary|payroll/i) }
    end

    # The account already holds the same operations, entered by hand or loaded
    # from another file.
    def by_operations(section)
      wanted = section.operations.map { |row| [ row.date, -row.amount ] }.tally
      ranked = free_accounts(section).map do |account|
        held = recorded(account, section)
        shared = wanted.sum { |key, count| [ count, held.fetch(key, 0) ].min }
        possible = [ wanted.values.sum, held.values.sum ].min
        [ account, shared, possible ]
      end.sort_by { |_account, shared, _possible| -shared }

      best, runner_up = ranked.first(2)
      return unless best

      account, shared, possible = best
      return if shared < MIN_SHARED_OPERATIONS || shared < possible * MIN_SHARED_PART || shared < 2 * runner_up.to_a[1].to_i

      [ account, "operations", shared ]
    end

    # A loan of the sum that was lent, or with the debt that is left.
    def by_amount(section)
      return unless section.loan? && section.balance_known?

      lent = -section.operations.map(&:amount).select(&:negative?).sum
      sole(section, "amount") do |account|
        about?(account.accountable.try(:initial_balance), lent) || about?(account.balance, section.final_balance)
      end
    end

    # The nearest loan by date, provided this is the nearest contract to it too.
    def by_close_date(section)
      mutually_nearest(section, CLOSE_DATE_DAYS) { |date, contract| (date - contract).to_i.abs }
    end

    # Two parts of the date agree and the third is a slip of the pen. Comes
    # before anything that only looks at how far apart the dates are.
    def by_misspelled_date(section)
      contract = section.opened_on
      return unless contract

      sole(section, "close_date") do |account|
        date = date_of(account)
        date && [ date.day == contract.day, date.month == contract.month, date.year == contract.year ].count(true) == 2
      end
    end

    def by_wrong_year(section)
      mutually_nearest(section, WRONG_YEAR_DAYS) do |date, contract|
        (-1..1).map { |shift| (date.next_year(contract.year - date.year + shift) - contract).to_i.abs }.min
      end
    end

    # The bank's only account of this kind and currency left, on both sides.
    def by_elimination(section)
      return if section.auxiliary?

      alike = open_sections.count { |other| other.kind == section.kind && other.currency == section.currency && !other.auxiliary? }
      return unless alike == 1

      if section.loan?
        # A loan at this bank, or one that neither bank nor date speaks against.
        sole(section, "only_one") { |account| same_bank?(account) } ||
          sole(section, "only_one") { |account| date_of(account).nil? }
      else
        sole(section, "only_one") { |account| same_bank?(account) }
      end
    end

    # The one free account the block holds for, if it is only one.
    def sole(section, reason, &)
      found = free_accounts(section).select(&)
      [ found.first, reason ] if found.one?
    end

    # The block measures the days between an account's date and a contract's.
    def mutually_nearest(section, limit)
      return unless section.opened_on

      distance = ->(account, contract) { (date = date_of(account)) && yield(date, contract.opened_on) }
      account = nearest(free_accounts(section), limit) { |candidate| distance.call(candidate, section) }
      return unless account

      contracts = open_sections.select { |other| other.opened_on && other.accepts?(account) }
      [ account, "close_date" ] if nearest(contracts, limit) { |other| distance.call(account, other) } == section
    end

    # The candidate with the smallest distance, unless two are equally near.
    def nearest(candidates, limit)
      ranked = candidates.filter_map { |candidate| (gap = yield(candidate)) && gap <= limit && [ gap, candidate ] }.sort_by(&:first)
      return if ranked.empty? || (ranked.size > 1 && ranked[0].first == ranked[1].first)

      ranked.first.last
    end

    # A name is written by the user, a start date is often left at its default.
    def date_of(account)
      date_in_name(account) || account.accountable.try(:start_date)
    end

    def date_in_name(account)
      day, month, year = account.name.match(DATE_IN_NAME)&.captures&.map(&:to_i)
      return unless day

      year += 2000 if year < 100
      Date.new(year, month, day) if Date.valid_date?(year, month, day)
    end

    def about?(value, target)
      value.present? && target.positive? && (value.to_d.abs - target).abs <= target * AMOUNT_TOLERANCE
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

    # Of every bank: an account that is one bank's is not another's.
    def numbers
      @numbers ||= statement.family.bank_account_numbers.includes(:account)
        .index_by { |known| [ known.bank_key, known.number, known.currency ] }
    end
end

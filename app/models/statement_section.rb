# One account inside a statement file: a salary account, a card, a loan. Holds
# the operations read from the file and what is to become of them.
class StatementSection < ApplicationRecord
  KINDS = %w[depository credit_card loan].freeze
  ACCOUNTABLE_TYPES = { "depository" => "Depository", "credit_card" => "CreditCard", "loan" => "Loan" }.freeze

  belongs_to :account_statement, inverse_of: :sections
  belongs_to :account, optional: true

  # existing: goes to `account`. new_account: an account is created for it.
  # joined: goes wherever the statement's main account goes. ignored: nothing
  # is loaded.
  enum :decision, { existing: "existing", new_account: "new_account", joined: "joined", ignored: "ignored" }, validate: true, default: "new_account"
  # What the suggested account was recognized by; see StatementSection::Matcher.
  enum :match_reason,
       { number: "number", operations: "operations", contract_date: "contract_date", digits: "digits", name: "name", amount: "amount", close_date: "close_date", only_one: "only_one" },
       prefix: :matched_by, validate: { allow_nil: true }

  validates :kind, inclusion: { in: KINDS }
  validates :number, :name, :currency, presence: true
  validates :account, presence: true, if: :existing?
  validate :account_in_family
  validate :main_section_present, if: :joined?

  delegate :family, to: :account_statement

  def operations
    @operations ||= rows.map { |row| StatementReader::Row.from_h(row) }
  end

  def loan? = kind == "loan"
  def debt? = kind != "depository"

  # Nothing worth a look: the operations just follow the main account.
  def routine?
    auxiliary? && !new_account?
  end

  def main_section
    @main_section ||= account_statement.main_section_for(self)
  end

  def skipped?
    ignored? || (joined? && main_section.ignored?)
  end

  # Whether the bank's figure for the end of the period is known, from the file
  # or because the loan was both lent and repaid in it.
  def balance_known?
    !closing_balance.nil? || lent_within_file?
  end

  # A new account needs a balance to start from. Where the file has none, only
  # the user knows it.
  def needs_balance?
    !balance_known? && stated_balance.nil?
  end

  # The balance after the last operation, as the account stores it: what is
  # owed is positive on cards and loans.
  def final_balance
    return closing_balance * (debt? ? -1 : 1) if closing_balance
    return stated_balance if stated_balance
    return balance_change if lent_within_file?

    lowest_possible_balance
  end

  # What the operations add to the account's stored balance.
  def balance_change
    total = operations.sum(BigDecimal("0"), &:amount)
    debt? ? -total : total
  end

  # An account that is never overdrawn must have started with enough to cover
  # its lowest point, which bounds what is left on it now. A starting point for
  # the user to correct, never used without asking.
  def lowest_possible_balance
    return BigDecimal("0") if debt?

    running = BigDecimal("0")
    lowest = operations.map { |row| running += row.amount }.min || 0
    running - [ lowest, 0 ].min
  end

  # Only accounts that could hold these operations at all: of this currency and
  # kind, and not named after another bank.
  def accepts?(candidate)
    return false unless candidate.currency == currency
    return false if other_bank?(candidate)

    case kind
    when "loan" then candidate.loan?
    when "credit_card" then candidate.credit_card?
    else candidate.depository?
    end
  end

  private
    def other_bank?(candidate)
      profile = AccountStatement::DocumentProfile
      theirs = profile.institution_key_for_account_text([ candidate.name, candidate.institution_name, candidate.institution_domain ].compact.join(" "))
      ours = profile.institution_key_for_account_text(account_statement.bank_name)
      theirs.present? && ours.present? && theirs != ours
    end

    def main_section_present
      errors.add(:decision, :invalid) if main_section.nil?
    end

    def lent_within_file?
      loan? && operations.any? { |row| row.amount.negative? }
    end

    def account_in_family
      errors.add(:account, :invalid) if account && account.family_id != account_statement&.family_id
    end
end

# One account inside a statement file: a salary account, a card, a loan. Holds
# the operations read from the file and what is to become of them.
class StatementSection < ApplicationRecord
  KINDS = %w[depository credit_card loan].freeze
  ACCOUNTABLE_TYPES = { "depository" => "Depository", "credit_card" => "CreditCard", "loan" => "Loan" }.freeze

  belongs_to :account_statement, inverse_of: :sections
  belongs_to :account, optional: true

  # existing: goes to `account`. new_account: an account is created for it.
  # ignored: nothing is loaded.
  enum :decision, { existing: "existing", new_account: "new_account", ignored: "ignored" }, validate: true, default: "new_account"
  # What the suggested account was recognized by; see StatementSection::Matcher.
  enum :match_reason, { number: "number", operations: "operations", contract_date: "contract_date", digits: "digits", only_one: "only_one" },
       prefix: :matched_by, validate: { allow_nil: true }

  validates :kind, inclusion: { in: KINDS }
  validates :number, :name, :currency, presence: true
  validates :account, presence: true, if: :existing?
  validate :account_in_family

  delegate :family, to: :account_statement

  def operations
    @operations ||= rows.map { |row| StatementReader::Row.from_h(row) }
  end

  def loan? = kind == "loan"
  def debt? = kind != "depository"

  # A current account the bank opened only to collect a loan's payments. With no
  # account of the user's to choose from, there is nothing to decide about it.
  def routine?
    kind == "depository" && new_account? && stated_balance.nil? && operations.any? { |row| row.channel == "loan" }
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

  # Only accounts that could hold these operations at all.
  def accepts?(candidate)
    return false unless candidate.currency == currency

    case kind
    when "loan" then candidate.loan?
    when "credit_card" then candidate.credit_card?
    else candidate.depository?
    end
  end

  private
    def lent_within_file?
      loan? && operations.any? { |row| row.amount.negative? }
    end

    def account_in_family
      errors.add(:account, :invalid) if account && account.family_id != account_statement&.family_id
    end
end

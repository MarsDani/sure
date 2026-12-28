# Which account a bank's own account or contract number stands for, learned
# when a statement is confirmed. The next statement with the same number needs
# no question. Without an account the number is one the user never wants loaded.
class BankAccountNumber < ApplicationRecord
  belongs_to :family
  belongs_to :account, optional: true

  validates :bank_key, :number, :currency, presence: true
  validates :number, uniqueness: { scope: %i[family_id bank_key currency] }
  validate :account_in_family

  private
    def account_in_family
      errors.add(:account, :invalid) if account && account.family_id != family_id
    end
end

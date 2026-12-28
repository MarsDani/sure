# One operation. `amount` is signed from the account's side: money in is
# positive, money out negative, for cards and loans too.
#
# channel        the way money took between the owner's own accounts, when the
#                statement gives it away; see OWN_CHANNELS and
#                StatementImport::TransferPairs
# time           "HH:MM:SS" when the bank prints it
# foreign_amount what the other side was charged or paid, in its own currency
# group          shared by an operation and the fee or tax charged for it
# fee            whether this is that fee
# category_key   a models.category.defaults key, when the bank or the merchant
#                code leaves no doubt
class StatementReader::Row
  ATTRIBUTES = %i[date time amount name details balance reference channel foreign_amount category_key group fee].freeze

  # Money that stays the owner's even while the account it went to is unknown.
  OWN_CHANNELS = %w[own koronapay card_remittance revolut_topup wise_topup].freeze
  # A repayment is only a transfer once the loan it pays has an account, and a
  # transfer whose sender the bank leaves out only once the other side is found.
  CHANNELS = [ *OWN_CHANNELS, "loan", "unnamed" ].freeze

  attr_reader(*ATTRIBUTES)

  def initialize(**attributes)
    ATTRIBUTES.each { |name| instance_variable_set(:"@#{name}", attributes[name]) }
  end

  def self.from_h(hash)
    hash = hash.to_h.transform_keys(&:to_sym)
    new(
      **hash.slice(*ATTRIBUTES),
      date: Date.iso8601(hash[:date]),
      amount: BigDecimal(hash[:amount]),
      balance: hash[:balance] && BigDecimal(hash[:balance]),
      foreign_amount: hash[:foreign_amount] && BigDecimal(hash[:foreign_amount])
    )
  end

  # Amounts as strings, so nothing is rounded on its way through JSON.
  def to_h
    ATTRIBUTES.to_h { |name| [ name.to_s, serialized(public_send(name)) ] }.compact
  end

  private
    def serialized(value)
      case value
      when BigDecimal then value.to_s("F")
      when Date then value.iso8601
      else value
      end
    end
end

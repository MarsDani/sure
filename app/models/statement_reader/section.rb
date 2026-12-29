# One account of a statement.
#
# kind     "depository", "credit_card" or "loan"
# number   the bank's own number for it, which is what later statements are
#          recognized by
# auxiliary  an account the bank opened for its own bookkeeping, such as to
#            collect a loan's payments; its operations belong with the main one
# opening/closing are the bank's figures, nil where the file prints none
class StatementReader::Section
  ATTRIBUTES = %i[number kind name currency opened_on opening closing total_in total_out period_start period_end rows skipped auxiliary].freeze

  attr_reader(*ATTRIBUTES)

  def initialize(**attributes)
    ATTRIBUTES.each { |name| instance_variable_set(:"@#{name}", attributes[name]) }
    @rows ||= []
    @skipped ||= 0
    @auxiliary ||= false
  end

  # Whether the file holds figures to check the operations against at all.
  def checkable?
    !opening.nil? && !closing.nil?
  end

  # Every operation was read, and read right: they add up to the bank's own
  # closing balance, to its turnover, and to each balance printed on the way.
  def verified?
    checkable? &&
      opening + rows.sum(BigDecimal("0"), &:amount) == closing &&
      turnover_matches? &&
      running_balance_matches?
  end

  private
    def turnover_matches?
      incoming, outgoing = rows.map(&:amount).partition(&:positive?).map { |amounts| amounts.sum(BigDecimal("0")).abs }
      (total_in.nil? || total_in == incoming) && (total_out.nil? || total_out == outgoing)
    end

    def running_balance_matches?
      rows.reduce(opening) do |balance, row|
        balance += row.amount
        return false if row.balance && row.balance != balance

        balance
      end
      true
    end
end

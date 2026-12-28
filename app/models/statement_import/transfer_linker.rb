# Turns the pairs StatementImport::TransferPairs finds into transfers. Looks at
# every statement loaded so far around the period, not just the latest, because
# the two sides of a transfer usually come from two banks' files.
class StatementImport::TransferLinker
  # The other side may lie just outside the period.
  MARGIN = 3.days

  attr_reader :family, :period, :confirmed, :unsure

  def initialize(family, period:)
    @family = family
    @period = (period.begin - MARGIN)..(period.end + MARGIN)
    @confirmed = @unsure = 0
  end

  def link
    StatementImport::TransferPairs.new(legs).pairs.each do |pair|
      next if rejected?(pair)

      transfer = transfer_for(pair)
      if pair.certain
        transfer.confirm!
        attach_fees(transfer)
        @confirmed += 1
      else
        @unsure += 1
      end
    end
  end

  private
    def legs
      transactions.values.reject { |transaction| facts(transaction)["fee"] }.map do |transaction|
        entry = transaction.entry
        statement = facts(transaction)
        StatementImport::TransferPairs::Leg.new(
          id: transaction.id,
          account_id: entry.account_id,
          date: entry.date,
          time: statement["time"],
          amount: -entry.amount,
          currency: entry.currency,
          channel: statement["channel"],
          foreign_amount: statement["foreign_amount"]&.to_d
        )
      end
    end

    # Operations that are not a side of a settled transfer yet.
    def transactions
      @transactions ||= begin
        settled = Transfer.confirmed
        Transaction.joins(:entry).includes(entry: :account)
          .where(entries: { account_id: family.accounts.select(:id), date: period, excluded: false, parent_entry_id: nil })
          .where.not(id: settled.select(:inflow_transaction_id))
          .where.not(id: settled.select(:outflow_transaction_id))
          .where.not(id: split_parents)
          .index_by(&:id)
      end
    end

    def split_parents
      Entry.where(id: Entry.where(account_id: family.accounts.select(:id)).where.not(parent_entry_id: nil).select(:parent_entry_id)).select(:entryable_id)
    end

    def facts(transaction)
      transaction.extra.to_h.fetch("statement", {})
    end

    # A suggestion made from amounts alone gives way to one that is proven.
    def transfer_for(pair)
      ids = [ pair.inflow.id, pair.outflow.id ]
      existing = Transfer.pending.where(inflow_transaction_id: ids).or(Transfer.pending.where(outflow_transaction_id: ids)).to_a
      same, others = existing.partition { |transfer| [ transfer.inflow_transaction_id, transfer.outflow_transaction_id ] == ids }
      others.each(&:destroy!)

      same.first || Transfer.create!(
        inflow_transaction: transactions.fetch(pair.inflow.id),
        outflow_transaction: transactions.fetch(pair.outflow.id)
      )
    end

    def rejected?(pair)
      rejected_pairs.include?([ pair.inflow.id, pair.outflow.id ])
    end

    def rejected_pairs
      @rejected_pairs ||= RejectedTransfer.where(inflow_transaction_id: transactions.keys)
        .pluck(:inflow_transaction_id, :outflow_transaction_id).to_set
    end

    # The commission and the tax charged for a transfer are part of its price.
    def attach_fees(transfer)
      [ transfer.outflow_transaction, transfer.inflow_transaction ].each do |leg|
        group = facts(leg)["group"]
        next unless group

        fees = fees_by_group.fetch([ leg.entry.account_id, group ], [])
        Transaction.where(id: fees.map(&:id), transfer_id: nil).update_all(transfer_id: transfer.id)
      end
    end

    def fees_by_group
      @fees_by_group ||= transactions.values
        .select { |transaction| facts(transaction)["fee"] }
        .group_by { |transaction| [ transaction.entry.account_id, facts(transaction)["group"] ] }
    end
end

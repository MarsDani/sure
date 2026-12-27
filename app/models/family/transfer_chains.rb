# Follows money through the family's accounts. RUB sent to a Turkish account,
# changed to TRY and then to EUR is two or three transfers; here it is one
# chain with the amount that went in, the amount that came out and what every
# hop cost against the market rate.
class Family::TransferChains
  # Money that stays on an account longer than this started a new journey.
  MAX_STOPOVER_DAYS = 10
  # The next hop carries on the last one when it moves about the same sum. A
  # little may be spent on the way or already be on the account.
  CARRIED_SHARE = ("0.85".to_d.."1.1".to_d)

  # `paid` and `received` include fees; the rates are units of the received
  # currency per unit paid.
  Step = Data.define(:transfer, :date, :arrived_on, :from_account, :to_account, :paid, :received, :market_rate) do
    def rate = received.amount / paid.amount
    def pending? = transfer.pending?
    def cost_percent = market_rate && (1 - rate / market_rate) * 100
    def conversion? = paid.currency != received.currency
  end

  Chain = Data.define(:steps, :cost, :cost_percent) do
    def paid = steps.first.paid
    def received = steps.last.received
    def date = steps.first.date
    def arrived_on = steps.last.arrived_on
    def rate = received.amount / paid.amount
    def multi_step? = steps.size > 1
    def pending? = steps.any?(&:pending?)
    def accounts = [ steps.first.from_account, *steps.map(&:to_account) ]
    def conversion? = paid.currency != received.currency
  end

  attr_reader :family, :user, :period

  def initialize(family, user:, period:)
    @family = family
    @user = user
    @period = period
  end

  # Newest first, transfers that went nowhere further included.
  def all
    @all ||= link(steps).map { |chain_steps| build_chain(chain_steps) }.sort_by(&:date).reverse
  end

  # What is worth showing: several hops, a conversion, or money lost on the way.
  def notable
    @notable ||= all.select { |chain| chain.multi_step? || chain.conversion? || chain.cost&.amount&.positive? }
  end

  # What the conversions and fees cost in the family's currency. Chains
  # without a known rate can't be counted and are left out.
  def total_cost
    Money.new(notable.filter_map { |chain| chain.cost&.amount }.sum(0.to_d), family.currency)
  end

  def uncounted
    notable.count { |chain| chain.cost.nil? }
  end

  def pending_count
    steps.count(&:pending?)
  end

  private
    # Each step carries on the open chain whose last arrival it matches best.
    def link(steps)
      steps.each_with_object([]) do |step, chains|
        previous = chains
          .select { |chain| continues?(chain.last, step) }
          .min_by { |chain| (step.paid.amount - chain.last.received.amount).abs }

        previous ? previous << step : chains << [ step ]
      end
    end

    def continues?(last, step)
      last.to_account == step.from_account &&
        last.received.currency == step.paid.currency &&
        (0..MAX_STOPOVER_DAYS).cover?((step.date - last.arrived_on).to_i) &&
        CARRIED_SHARE.cover?(step.paid.amount / last.received.amount)
    end

    def build_chain(chain_steps)
      first = chain_steps.first
      costs = chain_steps.map { |step| step_cost(step) }
      cost = costs.sum if costs.all?
      to_family = rates.rate(first.paid.currency.iso_code, family.currency, first.date)

      Chain.new(
        steps: chain_steps,
        cost: cost && Money.new(cost, family.currency),
        cost_percent: cost && to_family && cost / (first.paid.amount * to_family) * 100
      )
    end

    # What the step lost against the market, in the family's currency.
    def step_cost(step)
      return unless step.market_rate

      to_family = rates.rate(step.paid.currency.iso_code, family.currency, step.date)
      to_family && step.paid.amount * to_family * (1 - step.rate / step.market_rate)
    end

    def steps
      @steps ||= transfers.filter_map { |transfer| build_step(transfer) }.sort_by { |step| [ step.date, step.arrived_on ] }
    end

    def build_step(transfer)
      out_entry = transfer.outflow_transaction.entry
      in_entry = transfer.inflow_transaction.entry
      fees = transfer.fee_transactions.map(&:entry)
      paid = out_entry.amount + fees.select { |fee| fee.account_id == out_entry.account_id }.sum(&:amount)
      received = in_entry.amount.abs - fees.select { |fee| fee.account_id == in_entry.account_id }.sum(&:amount)
      return unless paid.positive? && received.positive?

      Step.new(
        transfer: transfer,
        date: out_entry.date,
        arrived_on: [ in_entry.date, out_entry.date ].max,
        from_account: out_entry.account,
        to_account: in_entry.account,
        paid: Money.new(paid, out_entry.currency),
        received: Money.new(received, in_entry.currency),
        market_rate: rates.rate(out_entry.currency, in_entry.currency, out_entry.date)
      )
    end

    # Payments onto loans and cards are transfers too, but they pay a debt off
    # rather than pass the money on.
    def transfers
      account_ids = user.accessible_accounts.where(family_id: family.id).assets.pluck(:id)
      transaction_ids = Entry.where(entryable_type: "Transaction", account_id: account_ids).select(:entryable_id)

      Transfer
        .where(outflow_transaction_id: transaction_ids.where(date: period.start_date..period.end_date))
        .where(inflow_transaction_id: transaction_ids)
        .includes(
          outflow_transaction: { entry: :account },
          inflow_transaction: { entry: :account },
          fee_transactions: :entry
        )
    end

    def rates
      @rates ||= Family::StoredRates.new(family)
    end
end

# What the family actually got when it moved money between currencies: the
# rate of every recorded transfer whose two legs are in different currencies,
# fees included, averaged by volume per currency pair and set against the
# market rate on the same days.
#
# Money that went RUB -> TRY -> EUR in two transfers has no RUB -> EUR transfer
# of its own, so pairs are also chained: the RUB -> EUR rate through TRY is the
# average RUB -> TRY rate times the average TRY -> EUR rate. Every route of up
# to MAX_HOPS transfers is listed, and the best one fills the summary matrix.
class Family::ConversionRates
  MAX_HOPS = 3

  Leg = Data.define(:transfer_id, :date, :from, :to, :paid, :received, :market_rate)

  # One recorded currency pair, `from` -> `to`.
  Direct = Data.define(:from, :to, :legs) do
    def count = legs.size
    def paid = legs.sum(&:paid)
    def received = legs.sum(&:received)
    def first_date = legs.map(&:date).min
    def last_date = legs.map(&:date).max

    # Units of `to` per unit of `from`, weighted by volume.
    def rate
      received / paid
    end

    def market_rate
      priced = legs.select(&:market_rate)
      return nil if priced.empty?

      priced.sum { |leg| leg.paid * leg.market_rate } / priced.sum(&:paid)
    end

    # How much less than the market the family got, as a share of the market
    # amount. Negative when it got more. Only legs with a stored market rate count.
    def loss_percent
      priced = legs.select(&:market_rate)
      market = priced.sum { |leg| leg.paid * leg.market_rate }
      return nil unless market.positive?

      (1 - priced.sum(&:received) / market) * 100
    end

    def via = []
    def steps = [ self ]
    def direct? = true
  end

  # A route through one or more intermediate currencies.
  Chain = Data.define(:steps) do
    def from = steps.first.from
    def to = steps.last.to
    def via = steps[1..].map(&:from)
    def rate = steps.map(&:rate).reduce(:*)
    def direct? = false

    def market_rate
      rates = steps.map(&:market_rate)
      rates.all? ? rates.reduce(:*) : nil
    end

    def loss_percent
      market = market_rate
      return nil unless market&.positive?

      (1 - rate / market) * 100
    end
  end

  attr_reader :family, :user, :period

  def initialize(family, user:, period:)
    @family = family
    @user = user
    @period = period
  end

  def legs
    @legs ||= load_legs
  end

  def direct
    @direct ||= legs.group_by { |leg| [ leg.from, leg.to ] }
                    .map { |(from, to), pair_legs| Direct.new(from: from, to: to, legs: pair_legs) }
                    .sort_by { |pair| [ pair.from, pair.to ] }
  end

  # Every route of two or more transfers, best rate first within each pair.
  def chains
    @chains ||= begin
      edges = direct.group_by(&:from)
      found = []

      walk = lambda do |path|
        return if path.size >= MAX_HOPS

        visited = [ path.first.from, *path.map(&:to) ]
        (edges[path.last.to] || []).each do |step|
          next if visited.include?(step.to)

          extended = path + [ step ]
          found << Chain.new(steps: extended)
          walk.call(extended)
        end
      end

      direct.each { |step| walk.call([ step ]) }
      found.sort_by { |chain| [ chain.from, chain.to, -chain.rate ] }
    end
  end

  def currencies
    @currencies ||= direct.flat_map { |pair| [ pair.from, pair.to ] }.uniq.sort
  end

  # The best route for `from` -> `to`, direct or chained. Nil when none.
  def best(from, to)
    routes_by_pair[[ from, to ]]&.max_by(&:rate)
  end

  def any?
    legs.any?
  end

  # How much better (positive) or worse a chain did than converting directly,
  # in percent. Nil when the pair was never converted directly.
  def advantage_over_direct(chain)
    direct_pair = direct.find { |pair| pair.from == chain.from && pair.to == chain.to }
    return nil unless direct_pair

    (chain.rate / direct_pair.rate - 1) * 100
  end

  private
    def routes_by_pair
      @routes_by_pair ||= (direct + chains).group_by { |route| [ route.from, route.to ] }
    end

    def load_legs
      rows = ActiveRecord::Base.connection.select_all(ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, legs_binds ]))
        SELECT transfers.id AS transfer_id,
               out_e.date AS date,
               out_e.currency AS from_currency,
               in_e.currency AS to_currency,
               out_e.amount + COALESCE((
                 SELECT SUM(fee_e.amount) FROM transactions fee_t
                 JOIN entries fee_e ON fee_e.entryable_type = 'Transaction' AND fee_e.entryable_id = fee_t.id
                 WHERE fee_t.transfer_id = transfers.id AND fee_e.account_id = out_e.account_id
               ), 0) AS paid,
               -in_e.amount - COALESCE((
                 SELECT SUM(fee_e.amount) FROM transactions fee_t
                 JOIN entries fee_e ON fee_e.entryable_type = 'Transaction' AND fee_e.entryable_id = fee_t.id
                 WHERE fee_t.transfer_id = transfers.id AND fee_e.account_id = in_e.account_id
               ), 0) AS received
        FROM transfers
        JOIN entries out_e ON out_e.entryable_type = 'Transaction' AND out_e.entryable_id = transfers.outflow_transaction_id
        JOIN entries in_e ON in_e.entryable_type = 'Transaction' AND in_e.entryable_id = transfers.inflow_transaction_id
        WHERE out_e.account_id IN (:account_ids)
          AND in_e.account_id IN (:account_ids)
          AND out_e.currency <> in_e.currency
          AND out_e.date BETWEEN :start_date AND :end_date
        ORDER BY out_e.date
      SQL

      rows.filter_map do |row|
        paid = row["paid"].to_d
        received = row["received"].to_d
        next unless paid.positive? && received.positive?

        date = row["date"].to_date
        Leg.new(
          transfer_id: row["transfer_id"],
          date: date,
          from: row["from_currency"],
          to: row["to_currency"],
          paid: paid,
          received: received,
          market_rate: market_rate(row["from_currency"], row["to_currency"], date)
        )
      end
    end

    def legs_binds
      {
        account_ids: account_ids.presence || [ nil ],
        start_date: period.start_date,
        end_date: period.end_date
      }
    end

    def account_ids
      scope = user ? user.accessible_accounts : family.accounts
      scope.where(family_id: family.id).pluck(:id)
    end

    # The stored market rate for the day, else the inverse of the stored
    # reverse rate. Never calls the provider.
    def market_rate(from, to, date)
      @market_rates ||= {}
      key = [ from, to, date ]
      return @market_rates[key] if @market_rates.key?(key)

      direct_rate = ExchangeRate.find_stored_rate(from: from, to: to, date: date)&.rate&.to_d
      inverse_rate = ExchangeRate.find_stored_rate(from: to, to: from, date: date)&.rate&.to_d unless direct_rate&.positive?

      @market_rates[key] =
        if direct_rate&.positive?
          direct_rate
        elsif inverse_rate&.positive?
          1 / inverse_rate
        end
    end
end

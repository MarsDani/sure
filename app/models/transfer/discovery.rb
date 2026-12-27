# Finds the transfers Family#auto_match_transfers! leaves alone because
# amounts by themselves don't prove them: conversions between accounts that
# aren't linked to a bank, and transfers a fee was withheld from on the way.
# Claude reads the descriptions of the candidate pairs and says which are one
# movement of money.
#
# Without Claude only conversions that fit the market rate closely and compete
# with nothing are taken. Whatever is found becomes a pending transfer, so the
# user confirms or rejects it like any other automatic match.
class Transfer::Discovery
  DATE_WINDOW = 4
  EXCHANGE_RATE_TOLERANCE = 0.08
  MIN_CONFIDENCE = 0.6
  MAX_PAIRS_PER_CALL = 60
  MAX_PAIRS = 300

  # What may be taken without Claude reading the descriptions.
  UNASSISTED_DATE_GAP = 2
  UNASSISTED_COST_PERCENT = 3

  Pair = Data.define(:outflow, :inflow, :cost_percent) do
    def date_gap = (inflow.date - outflow.date).to_i.abs
    def conversion? = outflow.currency != inflow.currency
  end

  attr_reader :family

  def initialize(family)
    @family = family
  end

  # @return [Array<Transfer>] the pending transfers created
  def run
    return [] if family.auto_match_transfers_disabled? || pairs.empty?

    accepted = claude? ? ask_claude : unassisted
    create_transfers(accepted)
  end

  def pairs
    @pairs ||= begin
      rows = conversion_rows + family.transfer_candidates_with_withheld_fee(date_window: DATE_WINDOW).to_a
      ids = rows.flat_map { |row| [ row.inflow_transaction_id, row.outflow_transaction_id ] }.uniq
      entries = Entry.where(entryable_type: "Transaction", entryable_id: ids).includes(:account).index_by(&:entryable_id)

      rows.filter_map { |row| build_pair(entries[row.outflow_transaction_id], entries[row.inflow_transaction_id]) }
        .sort_by { |pair| [ -pair.outflow.date.jd, pair.date_gap, pair.cost_percent&.abs || 100 ] }
        .first(MAX_PAIRS)
    end
  end

  private
    def conversion_rows
      family.transfer_match_candidates(
        date_window: DATE_WINDOW,
        exchange_rate_tolerance: EXCHANGE_RATE_TOLERANCE,
        include_rejected: false,
        require_common_writer: true,
        require_compatible_categories: true
      ).select { |row| row.match_rank == 1 }
    end

    def build_pair(outflow, inflow)
      return unless outflow && inflow
      return if outflow.split_child? || inflow.split_child?

      rate = rates.rate(outflow.currency, inflow.currency, outflow.date)
      cost = (1 - inflow.amount.abs / (outflow.amount * rate)) * 100 if rate
      Pair.new(outflow: outflow, inflow: inflow, cost_percent: cost&.round(2))
    end

    def rates
      @rates ||= Family::StoredRates.new(family)
    end

    def claude?
      Ai.available?(:match_transfers, family: family) && provider.present?
    end

    def provider
      @provider ||= Provider::Registry.get_provider(:anthropic)
    end

    # Best first. The same open pairs come back on every sync until the user
    # acts on them, so a list Claude has already answered isn't paid for twice.
    def ask_claude
      return [] if Rails.cache.read(answered_key) == fingerprint

      matches = pairs.each_slice(MAX_PAIRS_PER_CALL).flat_map do |slice|
        response = provider.match_transfers(pairs: slice.each_with_index.map { |pair, index| describe(pair, index) }, family: family)
        raise response.error unless response.success?

        response.data.map { |match| [ slice[match.id], match.confidence ] }
      end

      Rails.cache.write(answered_key, fingerprint, expires_in: 30.days)
      matches.select { |_, confidence| confidence >= MIN_CONFIDENCE }.sort_by { |_, confidence| -confidence }.map(&:first)
    end

    def describe(pair, index)
      { id: index, out: describe_entry(pair.outflow), in: describe_entry(pair.inflow), cost_percent: pair.cost_percent&.to_f }
    end

    def describe_entry(entry)
      { account: entry.account.name, date: entry.date.iso8601, amount: entry.amount.abs.to_f, currency: entry.currency, name: entry.name.to_s.first(200) }
    end

    def answered_key = "transfer_discovery:#{family.id}"

    def fingerprint
      @fingerprint ||= Digest::SHA256.hexdigest(pairs.map { |pair| "#{pair.outflow.id}:#{pair.inflow.id}" }.sort.join(","))
    end

    def unassisted
      uses = pairs.flat_map { |pair| [ pair.outflow.id, pair.inflow.id ] }.tally

      pairs.select do |pair|
        pair.conversion? && pair.cost_percent &&
          pair.cost_percent.abs <= UNASSISTED_COST_PERCENT &&
          pair.date_gap <= UNASSISTED_DATE_GAP &&
          uses[pair.outflow.id] == 1 && uses[pair.inflow.id] == 1
      end
    end

    def create_transfers(accepted)
      used = Set.new

      accepted.filter_map do |pair|
        ids = [ pair.outflow.id, pair.inflow.id ]
        next if ids.any? { |id| used.include?(id) }

        transfer = create_transfer(pair)
        next unless transfer

        used.merge(ids)
        transfer
      end
    end

    # In a savepoint of its own: a sync running alongside may have taken one of
    # the transactions, which costs this pair and none of the others.
    def create_transfer(pair)
      Transfer.transaction(requires_new: true) do
        Transfer.create!(outflow_transaction_id: pair.outflow.entryable_id, inflow_transaction_id: pair.inflow.entryable_id)
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      nil
    end
end

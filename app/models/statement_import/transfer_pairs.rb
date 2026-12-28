# Pairs the two sides of the owner's own transfers from what the statements say
# about them. Each way money can take leaves its own trace:
#
# * within one currency the same sum arrives, and the bank names the owner;
# * KoronaPay pays out minutes after the card was charged, now and then hours;
# * a transfer from card to card abroad arrives within a day, at the day's rate;
# * a wallet's top-up charges the card a sum the card's bank prints in the
#   wallet's currency.
#
# Works on plain values so the rules can be read, and tested, without records.
class StatementImport::TransferPairs
  Leg = Data.define(:id, :account_id, :date, :time, :amount, :currency, :channel, :foreign_amount) do
    def out? = amount.negative?
    def moment = time && Time.utc(date.year, date.month, date.day, *time.split(":").map(&:to_i))
  end

  # `certain` is false when something else fits just as well.
  Pair = Data.define(:outflow, :inflow, :certain)

  OWN_EVIDENCE = %w[own loan].freeze
  SAME_CURRENCY_DAYS = 2
  # Clocks of two banks differ a little, so the payout may seem to come first.
  KORONAPAY_MINUTES = (-10..1500)
  CARD_REMITTANCE_DAYS = 1
  TOPUP_DAYS = 1
  # A card's bank converts the top-up at its own rate, up to an eighth dearer.
  TOPUP_RATIO = ("0.97".to_d.."1.15".to_d)
  # How far a payout's rate may be from the usual one. Small transfers pay a
  # minimum fee, which shows as a worse rate.
  RATE_TOLERANCE = "0.3".to_d
  # Rates this close speak for the same exchange.
  RATE_AGREEMENT = "0.1".to_d

  def initialize(legs)
    @legs = legs
    @used = Set.new
  end

  def pairs
    @pairs ||= koronapay + card_remittances + topups + same_currency
  end

  private
    attr_reader :legs, :used

    def koronapay
      converted("koronapay") do |out, inflow|
        next unless out.moment && inflow.moment

        minutes = ((inflow.moment - out.moment) / 60).round
        minutes.abs if KORONAPAY_MINUTES.cover?(minutes)
      end
    end

    # A day is all the sending bank prints, so within it the closest rate wins.
    def card_remittances
      converted("card_remittance") do |out, inflow|
        days = (inflow.date - out.date).to_i.abs
        days if days <= CARD_REMITTANCE_DAYS
      end
    end

    # Nearest in time first, then nearest to the usual rate of this channel.
    def converted(channel)
      options = options_for(channel) { |out, inflow| yield(out, inflow) }
      usual = usual_rate(options)
      return [] unless usual

      scored = options.filter_map do |out, inflow, gap|
        deviation = (rate(out, inflow) / usual - 1).abs
        [ out, inflow, [ gap, deviation ] ] if deviation <= RATE_TOLERANCE
      end
      take(scored)
    end

    def topups
      %w[revolut_topup wise_topup].flat_map do |channel|
        scored = options_for(channel) do |out, inflow|
          next unless out.foreign_amount && inflow.foreign_amount

          days = (inflow.date - out.date).to_i.abs
          ratio = out.foreign_amount / inflow.foreign_amount
          [ days, (ratio - 1).abs ] if days <= TOPUP_DAYS && TOPUP_RATIO.cover?(ratio)
        end
        take(scored)
      end
    end

    def same_currency
      inflows = legs.reject(&:out?).group_by { |leg| [ leg.currency, leg.amount ] }

      scored = legs.select(&:out?).flat_map do |out|
        inflows.fetch([ out.currency, -out.amount ], []).filter_map do |inflow|
          days = (inflow.date - out.date).to_i.abs
          next if out.account_id == inflow.account_id || days > SAME_CURRENCY_DAYS
          next unless owner_named?(out) || owner_named?(inflow)

          # The bank naming the owner on both sides beats one that doesn't say.
          [ out, inflow, [ named_sides(out, inflow), days ] ]
        end
      end

      take(scored)
    end

    def owner_named?(leg) = OWN_EVIDENCE.include?(leg.channel)

    # 0 when both sides name the owner, 1 when one leaves the name out, 2 when
    # it names nobody we know.
    def named_sides(out, inflow)
      other = [ out, inflow ].reject { |leg| owner_named?(leg) }
      return 0 if other.empty?

      other.first.channel == "unnamed" ? 1 : 2
    end

    def options_for(channel)
      outflows, inflows = legs.select { |leg| leg.channel == channel }.partition(&:out?)

      outflows.product(inflows).filter_map do |out, inflow|
        next if out.account_id == inflow.account_id

        score = yield(out, inflow)
        [ out, inflow, score ] if score
      end
    end

    # The best option first, each leg once. A pair stays uncertain when an
    # equally good option leads to another account and was left over, or when
    # one side names somebody else.
    def take(scored)
      taken = scored.sort_by { |out, inflow, score| [ *score, out.date, out.id.to_s, inflow.id.to_s ] }.select do |out, inflow, _score|
        next if used.include?(out.id) || used.include?(inflow.id)

        used << out.id << inflow.id
      end

      taken.map do |out, inflow, score|
        rival = scored.any? do |other_out, other_in, other_score|
          other_score == score && (
            (other_out == out && used.exclude?(other_in.id) && other_in.account_id != inflow.account_id) ||
            (other_in == inflow && used.exclude?(other_out.id) && other_out.account_id != out.account_id)
          )
        end
        Pair.new(outflow: out, inflow: inflow, certain: !rival && Array(score).first != 2)
      end
    end

    # The rate that explains the most payments and payouts, since wrong pairs
    # disagree with each other and right ones don't. Between equals, the one
    # seen on the pair closest in time.
    def usual_rate(options)
      options.map { |out, inflow, gap| [ rate(out, inflow), gap ] }.uniq.max_by do |candidate, gap|
        agreeing = options.select { |out, inflow, _gap| (rate(out, inflow) / candidate - 1).abs <= RATE_AGREEMENT }
        [ agreeing.map { |out, _inflow, _gap| out.id }.uniq.size + agreeing.map { |_out, inflow, _gap| inflow.id }.uniq.size, -gap ]
      end&.first
    end

    def rate(out, inflow)
      out.amount.abs / inflow.amount
    end
end

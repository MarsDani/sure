require "test_helper"

class StatementImport::TransferPairsTest < ActiveSupport::TestCase
  test "pairs equal sums when the bank names the owner on both sides" do
    pairs = pairs_of(leg(1, "a", -500, channel: "own"), leg(2, "b", 500, channel: "own"))

    assert_equal [ [ 1, 2, true ] ], pairs
  end

  test "is not sure when the other side names somebody else" do
    assert_equal [ [ 1, 2, false ] ], pairs_of(leg(1, "a", -500, channel: "own"), leg(2, "b", 500))
  end

  test "is not sure when the money could have gone to either of two accounts" do
    pairs = pairs_of(leg(1, "a", -500, channel: "own"), leg(2, "b", 500, channel: "own"), leg(3, "c", 500, channel: "own"))

    assert_equal [ [ 1, 2, false ] ], pairs
  end

  test "leaves equal sums alone when no side mentions the owner" do
    assert_empty pairs_of(leg(1, "a", -500), leg(2, "b", 500))
  end

  test "pairs KoronaPay payments with payouts by time and rate" do
    pairs = pairs_of(
      leg(1, "ozon", -5000, channel: "koronapay", time: "12:00:00"),
      leg(2, "ozon", -9000, channel: "koronapay", time: "12:03:00"),
      leg(3, "vakif", 2750, channel: "koronapay", time: "12:04:00", currency: "TRY"),
      # Two hours late, yet the only one at a likely rate.
      leg(4, "vakif", 4950, channel: "koronapay", time: "14:10:00", currency: "TRY")
    )

    assert_equal [ [ 1, 3, true ], [ 2, 4, true ] ], pairs.sort
  end

  test "pairs two card transfers of one day by the closer rate" do
    pairs = pairs_of(
      leg(1, "alfa", -4400, channel: "card_remittance"), leg(2, "alfa", -5200, channel: "card_remittance"),
      leg(3, "vakif", 2742, channel: "card_remittance", currency: "TRY"), leg(4, "vakif", 2320, channel: "card_remittance", currency: "TRY")
    )

    assert_equal [ [ 1, 4, true ], [ 2, 3, true ] ], pairs.sort
  end

  test "pairs a top-up with what the card was charged for it" do
    pairs = pairs_of(
      leg(1, "vakif", -1100, channel: "revolut_topup", currency: "TRY", foreign_amount: 22),
      leg(2, "vakif", -1100, channel: "wise_topup", currency: "TRY", foreign_amount: 22),
      leg(3, "revolut", 20, channel: "revolut_topup", currency: "EUR", foreign_amount: BigDecimal("20.3"))
    )

    assert_equal [ [ 1, 3, true ] ], pairs
  end

  private
    def pairs_of(*legs)
      StatementImport::TransferPairs.new(legs).pairs.map { |pair| [ pair.outflow.id, pair.inflow.id, pair.certain ] }
    end

    def leg(id, account, amount, channel: nil, time: nil, currency: "RUB", foreign_amount: nil)
      StatementImport::TransferPairs::Leg.new(
        id: id, account_id: account, date: Date.new(2026, 3, 5), time: time,
        amount: amount.to_d, currency: currency, channel: channel, foreign_amount: foreign_amount&.to_d
      )
    end
end

require "test_helper"

class Transfer::DiscoveryTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @user = users(:empty)
    @rub = account("Alfa", "RUB")
    @try = account("Vakif", "TRY")
    @usd = account("Revolut", "USD")
    @usd_two = account("Wise", "USD")
    ExchangeRate.create!(from_currency: "RUB", to_currency: "TRY", date: 5.days.ago.to_date, rate: 0.5)
  end

  test "without Claude a conversion that fits the rate alone becomes a pending transfer" do
    out = entry(@rub, 1_000)
    into = entry(@try, -495, date: 4.days.ago.to_date)

    transfer = discover.sole

    assert transfer.pending?
    assert_equal [ out.entryable_id, into.entryable_id ], [ transfer.outflow_transaction_id, transfer.inflow_transaction_id ]
  end

  test "without Claude competing or costly conversions are left alone" do
    entry(@rub, 1_000)
    entry(@try, -495)
    entry(@try, -498)

    assert_empty discover
  end

  test "without Claude a withheld fee is never guessed" do
    entry(@usd, 100)
    entry(@usd_two, -98)

    assert_empty discover
  end

  test "Claude decides from the descriptions" do
    transfer_out = entry(@usd, 100, name: "Transfer to Wise")
    transfer_in = entry(@usd_two, -98, name: "Received from Revolut")
    entry(@usd, 101, name: "Supermarket")
    with_claude do |provider|
      provider.expects(:match_transfers).with do |pairs:, family:|
        @sent = pairs
        family == @family
      end.returns(answer { @sent.filter_map { |pair| [ pair[:id], 0.95 ] if pair[:out][:name] == "Transfer to Wise" } })

      transfer = discover.sole

      assert_equal [ transfer_out.entryable_id, transfer_in.entryable_id ], [ transfer.outflow_transaction_id, transfer.inflow_transaction_id ]
      assert transfer.pending?
    end
  end

  test "answers below the threshold and second uses of a transaction are dropped" do
    entry(@usd, 100, name: "One")
    entry(@usd, 99, name: "Two")
    entry(@usd_two, -98)
    with_claude do |provider|
      provider.expects(:match_transfers).with { |pairs:, **| @sent = pairs }.returns(answer { @sent.map { |pair| [ pair[:id], pair[:out][:name] == "One" ? 0.7 : 0.9 ] } })

      assert_equal "Two", discover.sole.outflow_transaction.entry.name
    end
  end

  test "a pair the user rejected is not offered again" do
    out = entry(@usd, 100)
    into = entry(@usd_two, -98)
    RejectedTransfer.create!(outflow_transaction: out.transaction, inflow_transaction: into.transaction)

    assert_empty Transfer::Discovery.new(@family).pairs
  end

  test "nothing runs while automatic matching is off" do
    entry(@rub, 1_000)
    entry(@try, -495)
    @family.update!(auto_match_transfers_disabled: true)

    assert_empty discover
  end

  private
    def discover = Transfer::Discovery.new(@family).run

    def account(name, currency)
      @family.accounts.create!(name: name, currency: currency, balance: 0, owner: @user, accountable: Depository.new)
    end

    def entry(account, amount, name: "Movement", date: 5.days.ago.to_date)
      create_transaction(account: account, amount: amount, currency: account.currency, name: name, date: date)
    end

    def with_claude
      provider = mock("claude")
      Ai.stubs(:available?).with(:match_transfers, family: @family).returns(true)
      Provider::Registry.stubs(:get_provider).with(:anthropic).returns(provider)
      yield provider
    end

    # Built when Discovery reads it, so the block sees the pairs that were sent.
    def answer(&matches)
      Object.new.tap do |response|
        response.define_singleton_method(:success?) { true }
        response.define_singleton_method(:data) { matches.call.map { |id, confidence| Provider::LlmConcept::TransferMatch.new(id: id, confidence: confidence) } }
      end
    end
end

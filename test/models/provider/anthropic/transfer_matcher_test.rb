require "test_helper"
require "ostruct"

class Provider::Anthropic::TransferMatcherTest < ActiveSupport::TestCase
  PAIRS = [
    { id: 0, out: { account: "Alfa", name: "Transfer" }, in: { account: "Vakif", name: "Incoming" }, cost_percent: 1.2 },
    { id: 1, out: { account: "Alfa", name: "Cafe" }, in: { account: "Vakif", name: "Refund" }, cost_percent: 0.4 }
  ].freeze

  test "maps the reported pairs and drops ids that were not offered" do
    result = matcher("matches" => [ { "id" => 0, "confidence" => 0.9 }, { "id" => 7, "confidence" => 0.99 }, { "id" => 1, "confidence" => "high" } ]).match

    assert_equal [ [ 0, 0.9 ] ], result.map { |match| [ match.id, match.confidence ] }
  end

  test "an empty answer is no matches" do
    assert_empty matcher("matches" => []).match
  end

  test "raises when the model answers without the tool" do
    client = client_returning([ OpenStruct.new(type: :text, text: "Both look fine.") ])

    assert_raises(Provider::Anthropic::Error) { Provider::Anthropic::TransferMatcher.new(client, model: "claude-haiku-4-5", pairs: PAIRS).match }
  end

  private
    def matcher(input)
      client = client_returning([ OpenStruct.new(type: :tool_use, name: "report_transfer_matches", input: input) ])
      Provider::Anthropic::TransferMatcher.new(client, model: "claude-haiku-4-5", pairs: PAIRS)
    end

    def client_returning(content)
      response = OpenStruct.new(content: content, stop_reason: :tool_use, usage: OpenStruct.new(input_tokens: 10, output_tokens: 5))
      messages = mock("messages")
      messages.stubs(:create).returns(response)
      OpenStruct.new(messages: messages)
    end
end

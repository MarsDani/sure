require "test_helper"

class PdfImport::AutopilotTest < ActiveSupport::TestCase
  setup do
    @import = imports(:pdf_with_rows)
    @import.update_columns(rows_count: 2, account_id: accounts(:depository).id)
    Setting.statement_autopilot = true
  end

  teardown do
    Setting.statement_autopilot = false
  end

  test "does nothing when the autopilot is off" do
    Setting.statement_autopilot = false
    @import.expects(:publish_later).never

    assert_equal :disabled, PdfImport::Autopilot.new(@import).run
  end

  test "publishes a clean statement that already has an account" do
    @import.stubs(:publishable?).returns(true)
    @import.expects(:publish_later).once

    assert_equal :published, PdfImport::Autopilot.new(@import).run
  end

  test "leaves a statement with invalid rows for review" do
    @import.stubs(:publishable?).returns(false)
    @import.expects(:publish_later).never

    assert_equal :needs_review, PdfImport::Autopilot.new(@import).run
  end

  test "waits until rows have been extracted" do
    @import.update_columns(rows_count: 0)
    @import.expects(:publish_later).never

    assert_equal :not_ready, PdfImport::Autopilot.new(@import).run
  end

  test "links the matched account when the match is confident" do
    account = accounts(:depository)
    @import.update_columns(account_id: nil)
    @import.stubs(:account_statement).returns(statement_matching(account, confidence: "0.75"))
    @import.define_singleton_method(:assign_account!) { |target| update_columns(account_id: target.id) }
    @import.stubs(:publishable?).returns(true)
    @import.expects(:publish_later).once

    assert_equal :published, PdfImport::Autopilot.new(@import).run
    assert_equal account.id, @import.reload.account_id
  end

  test "does not link an account on a weak match" do
    @import.update_columns(account_id: nil)
    @import.stubs(:account_statement).returns(statement_matching(accounts(:depository), confidence: "0.45"))
    @import.expects(:assign_account!).never
    @import.expects(:publish_later).never

    assert_equal :needs_account, PdfImport::Autopilot.new(@import).run
  end

  test "reports an error instead of raising" do
    @import.stubs(:publishable?).raises(StandardError, "boom")

    assert_equal :error, PdfImport::Autopilot.new(@import).run
  end

  test "starts nothing for uploads when the autopilot is off" do
    Setting.statement_autopilot = false

    assert_equal [], PdfImport::Autopilot.start_imports_for([ stub(pdf?: true) ])
  end

  private
    def statement_matching(account, confidence:)
      stub(reload: nil, assign_account_match: nil, save!: true, suggested_account: account, match_confidence: confidence.to_d)
    end
end

require "test_helper"
require_relative "document_profile_test"

class AccountStatement::DocumentMatchingTest < ActiveSupport::TestCase
  Texts = AccountStatement::DocumentProfileTest

  setup do
    @family = families(:dylan_family)
    @card = create_account("KK", CreditCard.new, currency: "RUB", institution_name: "Альфа-Банк")
    @salary = create_account("Зарплатный счет", Depository.new, currency: "RUB", institution_name: "Альфа-Банк")
    @loan_may = create_account("КН 21.05.2024", Loan.new, currency: "RUB", institution_name: "Альфа-Банк", balance: 30_000)
    @loan_feb = create_account("КН 14.02.2025", Loan.new, currency: "RUB", institution_name: "Альфа-Банк", balance: 149_133.45)
    @ozon = create_account("OZON", Depository.new, currency: "RUB")
    @vakif = create_account("VAKIF", Depository.new, currency: "TRY")
    @revolut_eur = create_account("Revolut EUR", Depository.new, currency: "EUR")
    @revolut_usd = create_account("Revlut USD", Depository.new, currency: "USD")
    @paypal = create_account("PayPal", Depository.new, currency: "EUR")
  end

  test "an unlinked upload takes the document's currency over the family's" do
    statement = upload(Texts::REVOLUT_TEXT)

    assert_equal "EUR", statement.currency
    assert_equal "Revolut", statement.institution_name_hint
  end

  test "an unlinked upload in euros is read in euros" do
    statement = AccountStatement.create_from_upload!(
      family: @family,
      account: nil,
      file: Rack::Test::UploadedFile.new(
        file_fixture("account_statements/trade_republic_it_2026_04.pdf"),
        "application/pdf",
        true,
        original_filename: "statement.pdf"
      )
    )

    assert_equal "EUR", statement.currency
  end

  test "matches each bank's statement to the only account it can be" do
    {
      Texts::REVOLUT_TEXT => @revolut_eur,
      Texts::VAKIF_TEXT => @vakif,
      Texts::OZON_TEXT => @ozon,
      Texts::PAYPAL_TEXT => @paypal,
      Texts::CARD_TEXT => @card
    }.each_with_index do |(text, account), index|
      statement = upload(text, filename: "Download#{index}.pdf")

      assert_equal account, statement.suggested_account, "expected #{account.name}"
      assert_operator statement.match_confidence, :>=, PdfImport::Autopilot::AUTO_LINK_CONFIDENCE
    end
  end

  test "tells loans at one bank apart by the contract date in the account name" do
    statement = upload(Texts::LOAN_TEXT)

    assert_equal @loan_may, statement.suggested_account
    assert_operator statement.match_confidence, :>=, PdfImport::Autopilot::AUTO_LINK_CONFIDENCE
  end

  test "tells loans apart by an outstanding amount equal to the balance" do
    @loan_may.update!(name: "Кредит на ремонт", balance: 31_917.51)

    statement = upload(Texts::LOAN_TEXT)

    assert_equal @loan_may, statement.suggested_account
    assert_operator statement.match_confidence, :>=, PdfImport::Autopilot::AUTO_LINK_CONFIDENCE
  end

  test "does not guess between loans nothing tells apart" do
    @loan_may.update!(name: "Кредит 1")
    @loan_feb.update!(name: "Кредит 2", balance: 10_000)

    statement = upload(Texts::LOAN_TEXT)

    assert_nil statement.suggested_account
  end

  test "a bank's later statement finds the account its earlier one was linked to" do
    @loan_may.update!(name: "Кредит 1")
    @loan_feb.update!(name: "Кредит 2", balance: 10_000)
    earlier = upload(Texts::LOAN_TEXT, filename: "earlier.pdf")
    earlier.link_to_account!(@loan_may)

    later = upload(Texts::LOAN_TEXT.sub("29.11.2026", "29.12.2026"), filename: "later.pdf")

    assert_equal @loan_may, later.suggested_account
    assert_operator later.match_confidence, :>=, PdfImport::Autopilot::AUTO_LINK_CONFIDENCE
  end

  test "reads statements uploaded before their text was used and suggests accounts" do
    statement = upload(Texts::VAKIF_TEXT, filename: "00158_1.pdf")
    statement.update_columns(institution_name_hint: "00158", account_name_hint: "00158", currency: "EUR",
                             suggested_account_id: nil, match_confidence: nil, sanitized_parser_output: {})

    result = AccountStatement.rematch_unmatched!(@family)

    assert_equal 1, result.checked
    assert_equal 1, result.suggested
    statement.reload
    assert_equal @vakif, statement.suggested_account
    assert_equal "TRY", statement.currency
    assert_equal "VakıfBank", statement.institution_name_hint
  end

  test "rematching leaves linked and rejected statements alone" do
    linked = upload(Texts::OZON_TEXT, filename: "ozon.pdf")
    linked.link_to_account!(@ozon)
    rejected = upload(Texts::CARD_TEXT, filename: "card.pdf")
    rejected.reject_match!

    AccountStatement::MetadataDetector.any_instance.expects(:refresh_document_profile).never

    assert_equal 0, AccountStatement.rematch_unmatched!(@family).checked
    assert rejected.reload.rejected?
  end

  private

    def create_account(name, accountable, currency:, institution_name: nil, balance: 0)
      @family.accounts.create!(name:, accountable:, currency:, institution_name:, balance:)
    end

    def upload(text, filename: "Download.pdf")
      Pdf::TextExtractor.stubs(:pages).returns([ text ])
      AccountStatement.create_from_upload!(
        family: @family,
        account: nil,
        file: uploaded_file(filename: filename, content_type: "application/pdf", content: "%PDF-1.4 #{filename} #{text.hash}")
      )
    end
end

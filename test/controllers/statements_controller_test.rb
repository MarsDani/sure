require "test_helper"

class StatementsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include StatementTestHelper

  setup do
    ensure_tailwind_build
    sign_in @user = users(:family_admin)
    Pdf::LayoutText.stubs(:extract).returns("")
  end

  test "asks where a new statement goes without leaving the page" do
    upload alfa_workbook, "alfa.xlsx"

    assert_redirected_to statements_url
    follow_redirect!
    assert_response :success
    assert_select "h3", text: "Альфа-Банк"
    assert_select "select[name^='sections']", count: 3
    assert_select "option[selected][value=?]", StatementInbox::MAIN_ACCOUNT, count: 1
  end

  test "the file field sends its files where the upload looks for them" do
    get statements_url

    assert_select "input[type=file][multiple][name=?]", "statements[files][]"
  end

  test "loads what was confirmed" do
    upload alfa_workbook, "alfa.xlsx"
    statement = AccountStatement.order(:created_at).last

    assert_difference -> { @user.family.accounts.count }, 1 do
      perform_enqueued_jobs(only: ImportJob) do
        post import_statements_url, params: { sections: answers(statement, "AB12" => { target: "skip" }) }
      end
    end

    assert_redirected_to statements_url
    assert statement.reload.statement_import.complete?
    assert_nil @user.family.bank_account_numbers.find_by!(number: "AB12").account
    follow_redirect!
    assert_select "form[action=?]", undo_statement_path(statement)
  end

  test "asks again when a balance is missing" do
    upload alfa_workbook, "alfa.xlsx"
    statement = AccountStatement.order(:created_at).last

    assert_no_difference "Import.count" do
      post import_statements_url, params: { sections: answers(statement, "AB12" => { target: "new", balance: "" }) }
    end
    assert_equal I18n.t("statements.import.balance_missing", account: statement.sections.last.name), flash[:alert]
  end

  test "refuses an account of another family" do
    upload alfa_workbook, "alfa.xlsx"
    statement = AccountStatement.order(:created_at).last
    foreign = families(:empty).accounts.create!(name: "Foreign", balance: 0, currency: "RUB", accountable: Depository.new)

    assert_no_difference "Import.count" do
      post import_statements_url, params: { sections: answers(statement, StatementTestHelper::SALARY => { target: foreign.id }) }
    end
    assert_equal I18n.t("statements.import.account_missing", account: statement.sections.first.name), flash[:alert]
  end

  test "undoes a load" do
    upload alfa_workbook, "alfa.xlsx"
    statement = AccountStatement.order(:created_at).last

    assert_no_difference [ "Entry.count", "Account.count" ] do
      perform_enqueued_jobs(only: [ ImportJob, RevertImportJob ]) do
        post import_statements_url, params: { sections: answers(statement) }
        patch undo_statement_url(statement)
      end
    end
  end

  test "says which files are no statements" do
    upload "plain text", "notes.txt"

    assert_equal I18n.t("statements.create.rejected", files: "notes.txt", count: 1), flash[:alert]
  end

  test "a guest has no business here" do
    sign_in family_guest

    get statements_url

    assert_redirected_to accounts_url
  end

  test "a personal edition sends the old vault here" do
    with_personal_edition do
      get account_statements_url
      assert_redirected_to statements_url
    end
  end

  private
    def upload(content, filename)
      file = Tempfile.new([ File.basename(filename, ".*"), File.extname(filename) ], binmode: true)
      file.write(content)
      file.rewind
      type = Marcel::MimeType.for(name: filename)
      post statements_url, params: { statements: { files: [ Rack::Test::UploadedFile.new(file.path, type, true, original_filename: filename) ] } }
    end

    def answers(statement, overrides = {})
      statement.sections.to_h do |section|
        [ section.id, overrides.fetch(section.number, { target: section.joined? ? "main" : "new", balance: "1000" }) ]
      end
    end
end

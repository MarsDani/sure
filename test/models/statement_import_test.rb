require "test_helper"

class StatementImportTest < ActiveSupport::TestCase
  include StatementTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    ImportJob.stubs(:perform_later).with { |import| import.reload.publish || true }
  end

  test "a workbook with several accounts loads into all of them and links them" do
    statement = recognized(alfa_workbook, "alfa.xlsx")
    load_everything(statement, balances: { SALARY => "8849.5" })

    salary, service, loan = statement.sections.reload.map(&:account)
    assert_equal salary, service, "the account that only collects the payments isn't kept"
    assert_equal BigDecimal("0"), opening_of(salary)
    assert_equal [ -20_000, BigDecimal("250.5"), 400, 600, 9900 ], salary.entries.where(entryable_type: "Transaction").pluck(:amount).sort
    assert_equal "loan_payment", salary.entries.find_by(amount: 600).entryable.kind
    assert_equal BigDecimal("1600"), opening_of(loan), "1000 are still owed after the 600 repaid"

    assert_equal 1, Transfer.confirmed.where(inflow_transaction_id: transaction_ids(loan)).count
    assert_equal 1, statement.statement_import.outcome["linked"]
  end

  test "money sent to an account elsewhere is no spending" do
    statement = recognized(alfa_workbook, "alfa.xlsx")
    load_everything(statement, balances: { SALARY => "8849.5" })

    assert_equal "funds_movement", statement.sections.first.account.entries.find_by(amount: 9900).entryable.kind
  end

  test "follows money from bank to bank with the fees it cost" do
    load_everything(recognized(alfa_workbook, "alfa.xlsx"), balances: { SALARY => "8849.5" })
    { "ozon.pdf" => OZON_TEXT, "vakif.pdf" => VAKIF_TEXT, "revolut.pdf" => REVOLUT_TEXT }.each do |filename, text|
      load_everything(recognized_pdf(text, filename))
    end

    route = Transfer.confirmed.to_a.map { |transfer| [ transfer.from_account.name, transfer.to_account.name, transfer.fee_transactions.count ] }
    assert_includes route, [ "Альфа: зарплатный счёт ·1111", "Ozon Банк ·3333", 0 ]
    assert_includes route, [ "Ozon Банк ·3333", "VakıfBank ·4444", 1 ]
    assert_includes route, [ "VakıfBank ·4444", "Revolut EUR", 1 ]
  end

  test "the same file again adds nothing and asks nothing" do
    load_everything(recognized_pdf(OZON_TEXT, "ozon.pdf"))
    again = recognized_pdf(OZON_TEXT, "ozon-again.pdf")

    assert again.sections.sole.matched_by_number?
    assert_no_difference -> { Entry.count } do
      StatementImport.start!(again, user: @user)
    end
    assert_equal 3, again.reload.statement_import.outcome["recorded"]
  end

  test "keeps a balance the user entered when the file has none" do
    account = existing_account("Кредит 15.01.2024", Loan.new, "RUB", 1000)
    statement = recognized(alfa_workbook, "alfa.xlsx")
    assert_equal account, statement.sections.last.account
    assert statement.sections.last.matched_by_contract_date?

    load_everything(statement, balances: { SALARY => "8849.5" })

    assert_equal BigDecimal("1600"), opening_of(account), "the 600 repaid before are part of today's 1000"
  end

  test "a movement within the account that was recorded before stops counting as spending" do
    account = existing_account("Зарплатный счет", Depository.new, "RUB", 5000)
    old = account.entries.create!(date: Date.new(2026, 3, 9), amount: 1000, currency: "RUB", name: "old", entryable: Transaction.new)
    statement = recognized(alfa_workbook, "alfa.xlsx")
    assert statement.sections.first.matched_by_name?

    load_everything(statement)

    assert_equal "funds_movement", old.entryable.reload.kind
    assert_equal 0, account.entries.where(date: old.date).sum(:amount), "the other half came with it"

    statement.statement_import.reload.revert
    assert_equal "standard", old.entryable.reload.kind
  end

  test "undoing removes what the file brought and restores the starting balance" do
    account = existing_account("Ozon", Depository.new, "RUB", 77)
    statement = recognized_pdf(OZON_TEXT, "ozon.pdf")
    load_everything(statement)
    assert_equal BigDecimal("100"), opening_of(account)

    statement.statement_import.reload.revert

    assert_equal 0, account.entries.where(entryable_type: "Transaction").count
    assert_equal BigDecimal("77"), opening_of(account)
    assert statement.statement_import.pending?
  end

  test "a fee read from a statement outlives a rejected transfer" do
    { "ozon.pdf" => OZON_TEXT, "vakif.pdf" => VAKIF_TEXT }.each { |filename, text| load_everything(recognized_pdf(text, filename)) }
    transfer = Transfer.confirmed.sole
    fee = transfer.fee_transactions.sole

    transfer.reject!

    assert_nil fee.reload.transfer_id
    assert Entry.exists?(entryable: fee)
  end

  test "loads nothing from a file that doesn't add up" do
    statement = recognized_pdf(T_BANK_TEXT.sub("449.00 ₽\n", "448.00 ₽\n"), "tbank.pdf")

    assert statement.reading_unreadable?
    assert_empty statement.sections
  end

  private
    def recognized(content, filename)
      statement = @family.account_statements.new(
        filename: filename, byte_size: content.bytesize, checksum: Digest::MD5.base64digest(filename),
        content_type: filename.end_with?("pdf") ? "application/pdf" : "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", currency: "RUB"
      )
      statement.save!(validate: false)
      statement.stubs(:original_file).returns(stub(download: content, attached?: true))
      AccountStatement::Recognition.new(statement, user: @user).run
      AccountStatement.find(statement.id).tap { |found| found.stubs(:original_file).returns(stub(download: content, attached?: true)) }
    end

    def recognized_pdf(text, filename)
      Pdf::LayoutText.stubs(:extract).returns(text)
      recognized("%PDF-#{filename}", filename)
    end

    def load_everything(statement, balances: {})
      statement.sections.each do |section|
        section.update!(stated_balance: balances.fetch(section.number, section.debt? ? 1000 : section.lowest_possible_balance)) unless section.balance_known? || section.existing?
      end
      StatementImport.start!(statement, user: @user)
      assert_equal "complete", statement.reload.statement_import.status, statement.statement_import.error
    end

    def existing_account(name, accountable, currency, balance)
      account = @family.accounts.create!(name: name, accountable: accountable, currency: currency, balance: balance, owner: @user)
      Account::OpeningBalanceManager.new(account).set_opening_balance(balance: balance)
      account
    end

    def opening_of(account)
      Account::OpeningBalanceManager.new(account).opening_balance
    end

    def transaction_ids(*accounts)
      Entry.where(account: accounts, entryable_type: "Transaction").select(:entryable_id)
    end
end

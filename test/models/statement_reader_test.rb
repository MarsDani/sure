require "test_helper"

class StatementReaderTest < ActiveSupport::TestCase
  include StatementTestHelper

  test "leaves a file of an unknown layout alone" do
    assert_nil read_pdf_text("Some other bank\n01.03.2026 Coffee 3.00")
    assert_nil StatementReader.read(workbook([ [ "Date", "Amount" ], [ "2026-03-01", 5 ] ]), filename: "table.xlsx")
    assert_nil StatementReader.read("date,amount", filename: "table.csv")
  end

  test "splits an Alfa-Bank export into its accounts and loans" do
    document = StatementReader.read(alfa_workbook, filename: "export.XLSX")

    assert_equal "alfa", document.bank_key
    assert_equal "ПЕТРОВ ИВАН СЕРГЕЕВИЧ", document.holder
    assert_equal [ [ "depository", StatementTestHelper::SALARY ], [ "depository", StatementTestHelper::SERVICE ], [ "loan", "AB12" ] ],
                 document.sections.map { |section| [ section.kind, section.number ] }
    assert_equal [ "RUB" ], document.sections.map(&:currency).uniq
  end

  test "signs Alfa-Bank amounts by their type and leaves pending ones out" do
    salary = StatementReader.read(alfa_workbook, filename: "export.xlsx").sections.first

    assert_equal [ 20_000, BigDecimal("-250.5"), -9900, -1000 ], salary.rows.map(&:amount)
    assert_equal 1, salary.skipped
    assert_equal "groceries", salary.rows.second.category_key
    assert_equal [ nil, nil, "own", "own" ], salary.rows.map(&:channel)
    assert_not salary.verified?, "the export has no balances to check against"
  end

  test "mirrors the principal of a repayment onto the loan" do
    service, loan = StatementReader.read(alfa_workbook, filename: "export.xlsx").sections.last(2)

    assert_includes service.name, "15.01.2024"
    assert_equal Date.new(2024, 1, 15), loan.opened_on
    assert_equal [ 600 ], loan.rows.map(&:amount)
  end

  test "reads an Ozon Bank statement oldest first and checks it" do
    document = read_pdf_text(StatementTestHelper::OZON_TEXT)
    section = document.sections.sole

    assert section.verified?
    assert_equal "40914810000000003333", section.number
    assert_equal [ 9900, -5000, -50 ], section.rows.map(&:amount)
    assert_equal [ "own", "koronapay", nil ], section.rows.map(&:channel)
    assert_equal section.rows.second.group, section.rows.third.group
    assert section.rows.third.fee
    assert_equal "1643301048", section.rows.second.reference
  end

  test "reads a VakifBank statement with names wrapped around the figures" do
    section = read_pdf_text(StatementTestHelper::VAKIF_TEXT).sections.sole

    assert section.verified?
    assert_equal "TRY", section.currency
    assert_equal BigDecimal("50"), section.opening
    assert_equal %w[KoronaPay Revolut], section.rows.first(2).map(&:name)
    assert_equal [ "koronapay", "revolut_topup", nil ], section.rows.map(&:channel)
    assert_equal BigDecimal("21.01"), section.rows.second.foreign_amount
    assert_equal section.rows.second.group, section.rows.third.group
  end

  test "tells Revolut debits from credits by the balance and skips pending and declined ones" do
    section = read_pdf_text(StatementTestHelper::REVOLUT_TEXT).sections.sole

    assert section.verified?
    assert_equal [ 20, BigDecimal("-12.5") ], section.rows.map(&:amount)
    assert_equal BigDecimal("20.3"), section.rows.first.foreign_amount
    assert_equal 1, section.skipped
    assert_equal Date.new(2026, 3, 31), section.period_end
  end

  test "recognizes a T-Bank statement that never names the bank" do
    document = read_pdf_text(StatementTestHelper::T_BANK_TEXT)

    assert_equal "Т-Банк", document.bank_name
    assert document.sections.sole.verified?
    assert_equal "Т-Банк ·6666", document.sections.sole.name
    assert_equal [ 1000, -449 ], document.sections.sole.rows.map(&:amount)
  end

  test "notices a figure that doesn't add up" do
    section = read_pdf_text(StatementTestHelper::T_BANK_TEXT.sub("449.00 ₽\n", "448.00 ₽\n")).sections.sole

    assert section.checkable?
    assert_not section.verified?
  end

  test "rows survive being stored" do
    row = read_pdf_text(StatementTestHelper::VAKIF_TEXT).sections.sole.rows.second
    restored = StatementReader::Row.from_h(JSON.parse(row.to_h.to_json))

    assert_equal row.to_h, restored.to_h
    assert_equal BigDecimal("-1050.5"), restored.amount
  end
end

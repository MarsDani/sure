require "test_helper"

class AccountStatement::DocumentProfileTest < ActiveSupport::TestCase
  LOAN_TEXT = <<~TEXT
    Выписка по кредиту по состоянию на 29.11.2026
    Клиент: Тестов Тест Тестович
    Тип кредита
    Номер договора
    Кредит наличными к тек. счету
    № TESTLOAN0001 от 21.05.2024
    40817810000000001234 (RUR)
    32 242,80 RUR
    31 917,51 RUR
    АО «АЛЬФА-БАНК»
  TEXT

  CARD_TEXT = <<~TEXT
    Выписка по кредитной карте по состоянию на 29.11.2026
    Тип кредита
    Кредитный договор
    КРЕДИТНАЯ КАРТА
    № TESTCARD0001 от 04.11.2025
    40817810000000005678 (RUR)
    500 000,00 RUR
    АО «АЛЬФА-БАНК»
  TEXT

  OZON_TEXT = <<~TEXT
    ООО «ОЗОН Банк», 123112, город Москва
    Справка о движении средств
    Номер лицевого счёта: № 40914810000000002390, открыт 10.11.2025
    Валюта: РОССИЙСКИЙ РУБЛЬ
    Входящий остаток: 1 629.30 ₽
  TEXT

  VAKIF_TEXT = <<~TEXT
    Account Transactions
    TEST USER
    Account No: 00000000000000001
    VB Cust. No. : 100000000
    IBAN
    : TR00 0001 5000 0000 0000 0000 01
    Account Type : VADESİZ TL
    International Virtual POS E-Commerce
    -Revolut**0000*
    -1.170,95
  TEXT

  REVOLUT_TEXT = <<~TEXT
    Выписка для EUR
    Дата выписки: 29 нояб. 2026г.
    Revolut Bank UAB Sucursal En España
    TEST USER
    IBAN ES0015830001000000000000
    Pago de PayPal Europe 100,00€
  TEXT

  PAYPAL_TEXT = <<~TEXT
    Historial de transacciones
    agosto 01, 2026 hasta octubre 31, 2026
    Fecha

    Descripción

    Estado

    Divisa

    Bruto

    Tarifa

    Neto

    01/10/2026
    Pago general
    Completado
    EUR
    200,00
    03/10/2026
    Retirada iniciada por el usuario
    EUR
    -25,00
    EUR
    -75,00
  TEXT

  test "reads an Alfa-Bank loan statement" do
    profile = AccountStatement::DocumentProfile.detect(LOAN_TEXT)

    assert_equal "alfa_bank", profile.institution_key
    assert_equal "Альфа-Банк", profile.institution_name
    assert_equal "loan", profile.account_kind
    assert_equal "RUB", profile.currency
    assert_equal "1234", profile.account_last4
    assert_equal [ Date.new(2024, 5, 21) ], profile.contract_dates
    assert_includes profile.amounts, BigDecimal("31917.51")
  end

  test "tells a credit card statement from a loan" do
    profile = AccountStatement::DocumentProfile.detect(CARD_TEXT)

    assert_equal "alfa_bank", profile.institution_key
    assert_equal "credit_card", profile.account_kind
    assert_equal "RUB", profile.currency
    assert_equal "5678", profile.account_last4
  end

  test "reads an Ozon Bank account statement" do
    profile = AccountStatement::DocumentProfile.detect(OZON_TEXT)

    assert_equal "ozon_bank", profile.institution_key
    assert_equal "depository", profile.account_kind
    assert_equal "RUB", profile.currency
    assert_equal "2390", profile.account_last4
    assert_empty profile.contract_dates
  end

  test "names the bank from the IBAN over the merchants a statement mentions" do
    profile = AccountStatement::DocumentProfile.detect(VAKIF_TEXT)

    assert_equal "vakifbank", profile.institution_key
    assert_equal "TRY", profile.currency
    assert_equal "depository", profile.account_kind
  end

  test "reads the currency from a Revolut statement title" do
    profile = AccountStatement::DocumentProfile.detect(REVOLUT_TEXT)

    assert_equal "revolut", profile.institution_key
    assert_equal "EUR", profile.currency
  end

  test "recognises a PayPal activity export without the bank's name" do
    profile = AccountStatement::DocumentProfile.detect(PAYPAL_TEXT)

    assert_equal "paypal", profile.institution_key
    assert_equal "EUR", profile.currency
  end

  test "finds nothing in unrelated text" do
    assert_nil AccountStatement::DocumentProfile.detect("Lorem ipsum dolor sit amet")
  end

  test "keeps only conclusions in the stored output" do
    output = AccountStatement::DocumentProfile.detect(LOAN_TEXT).to_output

    assert_equal %w[amounts contract_dates currency institution kind], output.keys.sort
    refute_includes output.to_json, "40817810000000001234"
    refute_includes output.to_json, "Тестов"

    restored = AccountStatement::DocumentProfile.from_output("document" => output)
    assert_equal "loan", restored.account_kind
    assert_includes restored.amounts, BigDecimal("31917.51")
  end

  test "names the bank of an account from its name or institution" do
    assert_equal "revolut", AccountStatement::DocumentProfile.institution_key_for_account_text("Revlut USD")
    assert_equal "alfa_bank", AccountStatement::DocumentProfile.institution_key_for_account_text("KK Альфа-Банк")
    assert_equal "ozon_bank", AccountStatement::DocumentProfile.institution_key_for_account_text("OZON")
    assert_nil AccountStatement::DocumentProfile.institution_key_for_account_text("Checking Account")
  end
end

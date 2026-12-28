require "zip"

# Invented statements laid out the way the banks lay out theirs.
module StatementTestHelper
  ALFA_HEADER = [ *StatementReader::AlfaBank::HEADER, nil, "Комментарий", "Кэшбэк", "Тип кэшбэка" ].freeze
  SALARY = "40817810000000001111".freeze
  SERVICE = "40817810000000002222".freeze

  OZON_TEXT = <<~TEXT.freeze
                                                   ООО «ОЗОН Банк», город Москва
    Справка о движении средств
    Владелец: Петров Иван Сергеевич
    Номер лицевого счёта: № 40914810000000003333, открыт 01.01.2026
    Период выписки: 01.03.2026 – 31.03.2026
    Входящий остаток: 100.00 ₽

    05.03.2026 12:00:00   16433010   Комиссия за             - 50.00 ₽         - 50.00 ₽           4 950.00 ₽
    05.03.2026 12:00:00   57         перевод
                                     денежных
                                     средств по
                                     карте 1111
                                     сумма
                                     5000.00 в
                                     KORONAPAY
                                     .COM/ONLI
                                     NE
                                     NOVOSIBIRS
                                     K RU дата
                                     2026-03-05
                                     время
                                     12:00:00, в
                                     том числе
                                     НДС.

                                                                                                     1
    \f05.03.2026 12:00:00   16433010   Списание по    - 5 000.00 ₽   - 5 000.00 ₽      5 000.00 ₽
    06.03.2026 00:40:32   48         переводу
                                     денежных
                                     средств по
                                     карте 1111
                                     сумма
                                     5000.00 в
                                     KORONAPAY
                                     .COM/ONLI
                                     NE
                                     NOVOSIBIRS
                                     K RU дата
                                     2026-03-05
                                     время
                                     12:00:00

    04.03.2026 09:00:00   10910012   Перевод        + 9 900.00 ₽   + 9 900.00 ₽   10 000.00 ₽
    04.03.2026 09:00:00   04         A000B
                                     через СБП.
                                     Отправитель
                                     : Иван
                                     Сергеевич П.
                                     Без НДС.

    Итого зачислений за период: 9 900.00 ₽
    Итого списаний за период: 5 050.00 ₽
    Исходящий остаток: 4 950.00 ₽
  TEXT

  VAKIF_TEXT = <<~TEXT.freeze
    Account Transactions
     IVAN PETROV

      VB Cust. No. : 1                                                                        Balance           : 1.747,40 TL
      IBAN             : TR10 0000 0000 0000 0000 0044 44                                     Date Range        : 01.03.2026 - 31.03.2026
      Account Type : VADESİZ TL                                                               Nickname          :

    DATE                  HOUR TRANSACTION ID                                   AMOUNT                  BALANCE TRANSACTION NAME
    05.03.2026            12:04 2026000000000001                                  2.750,00                2.800,00 FAST Instant Payment Received
    KOR1 IVAN PETROV Q-C-1 (05.03.2026 tarihli SENDER ÖDEME
    HİZMETLERİ A.Ş hesabından gelen FAST ödemesi)
                                                                                                                       International Virtual POS E-
    06.03.2026            10:00 2026000000000002                                 -1.050,50                1.749,50
                                                                                                                       Commerce
    Referans :1 Term Id :              - ISLEM NO :     -Revolut**5555*          Dublin    IE**** SAAT :10:00:01 Provizyon Kodu : 1 - 1 -
    D - Mcc: 4829 Kur ..:50,000000
                                                                                                                       Foreign Exchange Transaction Tax
    06.03.2026            10:00 2026000000000002                                         -2,10             1.747,40
                                                                                                                       Payment
    KAMBİYO MUAMELE VERGİSİ

    ***Dekont yerine kullanılamaz.
    www.vakifbank.com.tr | 444 0 724
  TEXT

  REVOLUT_TEXT = <<~TEXT.freeze
                                                                                            Выписка для EUR
                                                                                      Revolut Bank UAB

    IVAN PETROV
    Calle Mayor 1                                                              IBAN    ES0000000000000000005555

     Итого                          10,00€                       12,50€                          20,00€                          17,50€

    В статусе ожидания с 1 марта 2026г. по 31 марта 2026г.

     28 мар. 2026г.                  Glovo                              1,11€

    Операции по счету с 1 марта 2026г. по 31 марта 2026г.

     6 мар. 2026г.    6 мар. 2026г.    Пополнение счета с *1111                              20,00€                          30,00€
                                       Комиссия: 0,30€
                                       Отправитель: *1111

     7 мар. 2026г.    8 мар. 2026г.    Mercado                          12,50€                                               17,50€
                                       Получатель: Mercado, Valencia

    Отклоненные операции 1 марта 2026г. – 31 марта 2026г.

     9 мар. 2026г.      Uber                                            0,67€
  TEXT

  T_BANK_TEXT = <<~TEXT.freeze
     Выписка по договору №1234567890
    Баланс на 01.03.26                       343.00 ₽
    • Поступления                          1 000.00 ₽
    • Расходы                                - 449.00 ₽
    Баланс на 31.03.26                       894.00 ₽

     Операции по карте № 555555******6666 ПЕТРОВ ИВАН

    03.03.26             03.03.26    Пополнение через СБП. Перевод средств        + 1 000.00 ₽     + 1 000.00 ₽
                                     от организации
    10.03.26 09:56       10.03.26    Оплата в Сервисы Яндекса                         449.00 ₽          449.00 ₽
  TEXT

  private
    # Newest first, as the bank exports it.
    def alfa_rows
      loan = "Дог. AB12 от 150124ПЕТРОВ ИВАН СЕРГЕЕВИЧ"
      [
        alfa_row("20.03.2026", "Зарплатный счёт", SALARY, "Кофейня", 300, "Списание", status: "В обработке"),
        alfa_row("10.03.2026", "Текущий счёт", SERVICE, "#{loan} Погашение процентов", 400, "Списание", category: "Кредиты"),
        alfa_row("10.03.2026", "Текущий счёт", SERVICE, "#{loan} Погашение основного долга", 600, "Списание", category: "Кредиты"),
        alfa_row("09.03.2026", "Текущий счёт", SERVICE, "Между своими счетами", 1000, "Пополнение", status: nil),
        alfa_row("09.03.2026", "Зарплатный счёт", SALARY, "Между своими счетами", 1000, "Списание"),
        alfa_row("04.03.2026", "Зарплатный счёт", SALARY, "Иван Сергеевич П", 9900, "Списание", category: "Переводы"),
        alfa_row("02.03.2026", "Зарплатный счёт", SALARY, "ПЯТЁРОЧКА", 250.5, "Списание", mcc: 5411),
        alfa_row("01.03.2026", "Зарплатный счёт", SALARY, "Зарплата", 20_000, "Пополнение", status: nil)
      ]
    end

    def alfa_row(date, account, number, description, amount, type, status: "Выполнен", category: nil, mcc: nil)
      [ date, date, account, number, nil, nil, description, amount, "RUR", status, category, mcc, type ]
    end

    def alfa_workbook(rows = alfa_rows)
      workbook([ ALFA_HEADER, *rows ])
    end

    def workbook(rows)
      sheet = rows.map.with_index(1) do |cells, line|
        inner = cells.map.with_index do |value, column|
          next if value.nil?

          reference = "#{("A".ord + column).chr}#{line}"
          value.is_a?(Numeric) ? %(<c r="#{reference}"><v>#{value}</v></c>) : %(<c r="#{reference}" t="inlineStr"><is><t>#{value}</t></is></c>)
        end
        %(<row r="#{line}">#{inner.join}</row>)
      end

      Zip::OutputStream.write_buffer do |zip|
        zip.put_next_entry("[Content_Types].xml")
        zip.write(%(<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/></Types>))
        zip.put_next_entry("xl/workbook.xml")
        zip.write(%(<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"/>))
        zip.put_next_entry("xl/worksheets/sheet1.xml")
        zip.write(%(<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>#{sheet.join}</sheetData></worksheet>))
      end.string
    end

    def read_pdf_text(text)
      Pdf::LayoutText.stubs(:extract).returns(text)
      StatementReader.read("%PDF-", filename: "statement.pdf")
    end
end

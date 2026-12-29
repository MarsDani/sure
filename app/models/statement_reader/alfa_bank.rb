# Alfa-Bank's export of every account at once. The file never names the bank;
# its fixed header row is what identifies it. It prints no balances, so its
# accounts cannot be checked against a total.
#
# Loans have no lines of their own: a repayment is a debit on the current
# account that serves the loan and names the contract. Each contract becomes a
# section, mirrored from those debits.
class StatementReader::AlfaBank < StatementReader::Base
  HEADER = [ "Дата операции", "Дата проводки", "Название счета", "Номер счета", "Название карты", "Номер карты",
             "Описание операции", "Сумма", "Валюта", "Статус", "Категория", "MCC код", "Тип" ].freeze
  PENDING = "В обработке"

  CONTRACT = /Дог\.\s*([A-Z\d]+) от (\d{6})/
  PRINCIPAL = /Погашение (?:просроченного )?основного долга|Частичное досрочное погашение|Полное досрочное погашение/i
  INTEREST = /Погашение (?:просроченных )?процентов|Погашение штрафов/i
  DISBURSEMENT = /Предоставление кредита/i
  OWN = /\AМежду своими счетами|Перевод средств с доп\. счетов|Создание заявки на досрочное погашение с переводом/i
  # Bookkeeping inside the card's own account: it moves no money of the owner.
  CARD_BOOKKEEPING = /Погашение ОД|несанкционированн\S+ перерасход/i

  CATEGORIES = {
    "Продукты" => "groceries",
    "Супермаркеты" => "groceries",
    "Фастфуд" => "food_and_drink",
    "Кафе и рестораны" => "food_and_drink",
    "Транспорт" => "transportation",
    "Такси" => "transportation",
    "АЗС" => "transportation",
    "Авто" => "transportation",
    "Путешествия" => "travel",
    "Связь, интернет и ТВ" => "utilities",
    "ЖКХ" => "utilities",
    "Коммунальные услуги" => "utilities",
    "Цифровые товары" => "subscriptions",
    "Культура и искусство" => "entertainment",
    "Развлечения" => "entertainment",
    "Маркетплейсы" => "shopping",
    "Одежда и обувь" => "shopping",
    "Цветы" => "gifts_and_donations",
    "Здоровье" => "healthcare",
    "Медицина" => "healthcare",
    "Аптеки" => "healthcare",
    "Красота" => "personal_care",
    "Спорт" => "sports_and_fitness",
    "Дом и ремонт" => "home_improvement",
    "Штрафы и налоги" => "taxes",
    "Кредиты" => "loan_payments"
  }.freeze

  def recognized?
    source.workbook? && source.rows.first.to_a.first(HEADER.size).map { |cell| squish(cell) } == HEADER
  end

  def document
    unreadable!("no operations") if records.empty?

    StatementReader::Document.new(
      bank_key: "alfa",
      bank_name: "Альфа-Банк",
      holder: holder,
      sections: account_sections + loan_sections
    )
  end

  private
    # Oldest first; the file is newest first.
    def records
      @records ||= source.rows.drop(1).filter_map do |cells|
        next if cells[0].blank? || cells[3].blank?

        incoming = squish(cells[12]) == "Пополнение"
        amount = cells[7].is_a?(BigDecimal) ? cells[7] : decimal(cells[7])
        {
          date: Date.strptime(cells[0], "%d.%m.%Y"),
          account_name: squish(cells[2]),
          number: squish(cells[3]),
          description: squish(cells[6]),
          amount: incoming ? amount.abs : -amount.abs,
          currency: currency(cells[8]),
          pending: squish(cells[9]) == PENDING,
          category: squish(cells[10]),
          mcc: cells[11],
          comment: squish(cells[14])
        }
      end.reverse
    end

    def settled
      @settled ||= records.reject { |record| record[:pending] }
    end

    def account_sections
      records.group_by { |record| record[:number] }.map do |number, account_records|
        card = account_records.first[:account_name].match?(/кредитн\S+ карт/i)
        operations = account_records.reject { |record| record[:pending] || (card && record[:description].match?(CARD_BOOKKEEPING)) }

        StatementReader::Section.new(
          number: number,
          kind: card ? "credit_card" : "depository",
          name: account_name(account_records, card),
          currency: account_records.first[:currency],
          auxiliary: number != main_number && account_records.first[:account_name].match?(/\Aтекущий/i),
          period_start: period.min,
          period_end: period.max,
          rows: operations.map { |record| build_row(record) },
          skipped: account_records.count { |record| record[:pending] }
        )
      end
    end

    # The bank opens another "Текущий счёт" with every loan. The owner's real
    # account is the one named otherwise, or else the busiest.
    def main_number
      @main_number ||= begin
        accounts = records.reject { |record| record[:account_name].match?(/кредитн\S+ карт/i) }.group_by { |record| record[:number] }
        named = accounts.reject { |_number, account_records| account_records.first[:account_name].match?(/\Aтекущий/i) }
        (named.presence || accounts).max_by { |_number, account_records| account_records.size }&.first
      end
    end

    # The one loan a service account collects for tells it apart.
    def account_name(account_records, card)
      number = account_records.first[:number].last(4)
      return "Кредитная карта Альфа ·#{number}" if card

      name = "Альфа: #{account_records.first[:account_name].downcase} ·#{number}"
      loans = account_records.select { |record| loan_repayment?(record) }.filter_map { |record| contract(record) }.uniq
      loans.one? ? "#{name} (кредит от #{loans.first.last.strftime("%d.%m.%Y")})" : name
    end

    def loan_sections
      movements = settled.select { |record| loan_principal?(record) && !record[:account_name].match?(/кредитн\S+ карт/i) }

      movements.group_by { |record| contract(record) }.map do |(number, opened_on), loan_records|
        StatementReader::Section.new(
          number: number,
          kind: "loan",
          name: "Кредит Альфа от #{opened_on.strftime("%d.%m.%Y")}",
          currency: loan_records.first[:currency],
          opened_on: opened_on,
          period_start: period.min,
          period_end: period.max,
          rows: loan_records.map { |record| build_loan_row(record) }
        )
      end
    end

    # What leaves the current account pays the loan down, and the other way
    # round for the money lent.
    def build_loan_row(record)
      StatementReader::Row.new(
        date: record[:date],
        amount: -record[:amount],
        name: record[:amount].negative? ? "Погашение долга" : "Выдача кредита",
        details: record[:description],
        channel: "loan"
      )
    end

    def build_row(record)
      StatementReader::Row.new(
        date: record[:date],
        amount: record[:amount],
        name: name_for(record),
        details: [ record[:description], record[:comment].presence ].compact.join(". "),
        channel: channel_for(record),
        category_key: category_key(record)
      )
    end

    def name_for(record)
      description = record[:description]
      kind = record[:description][/Погашение [а-я ]+|Частичное досрочное погашение|Предоставление кредита/i]
      return "Перевод между своими счетами" if description.match?(OWN)
      return squish(kind) if kind && description.match?(CONTRACT)

      description
    end

    def channel_for(record)
      description = record[:description]
      return "own" if description.match?(OWN) || (loan_principal?(record) && record[:amount].positive?)
      return "loan" if loan_principal?(record)
      return "own" if own_names[:here] && description.delete(".").casecmp?(own_names[:here])
      return "unnamed" if own_names[:inside] && description.delete(".").casecmp?(own_names[:inside])

      "card_remittance" if own_names[:abroad] && record[:amount].negative? && description.delete(".").casecmp?(own_names[:abroad])
    end

    # The export shortens the owner to "Иван Сергеевич П" for a transfer to
    # another Russian bank and to "Ivan P" for one to a card abroad. Its
    # "Иван П" may be anyone of that name.
    def own_names
      @own_names ||= begin
        surname, *names = holder.to_s.split
        if names.any?
          { here: "#{names.join(" ")} #{surname.first}", inside: "#{names.first} #{surname.first}", abroad: "#{latin(names.first)} #{latin(surname.first)}" }
        else
          {}
        end
      end
    end

    def holder
      @holder ||= records.filter_map { |record| record[:description][/от \d{6}\s*([А-ЯЁ]+ [А-ЯЁ]+ [А-ЯЁ]+)/, 1] }.tally.max_by(&:last)&.first
    end

    def category_key(record)
      return "loan_payments" if loan_repayment?(record)
      return "fees" if record[:description].match?(/\AКомиссия/i)

      category_for_mcc(record[:mcc]) || CATEGORIES[record[:category]]
    end

    def loan_repayment?(record)
      record[:description].match?(CONTRACT) && record[:description].match?(Regexp.union(PRINCIPAL, INTEREST))
    end

    def loan_principal?(record)
      record[:description].match?(CONTRACT) && record[:description].match?(Regexp.union(PRINCIPAL, DISBURSEMENT))
    end

    def contract(record)
      number, date = record[:description].match(CONTRACT)&.captures
      [ number, Date.strptime(date, "%d%m%y") ] if number
    end

    def period
      @period ||= records.map { |record| record[:date] }.minmax
    end

    def currency(code)
      { "RUR" => "RUB" }.fetch(squish(code), squish(code))
    end
end

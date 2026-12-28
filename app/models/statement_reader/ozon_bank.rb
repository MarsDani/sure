# Ozon Bank's "Справка о движении средств": newest operation first, with the
# purpose wrapped into a column a few letters wide.
class StatementReader::OzonBank < StatementReader::Base
  STAMP = /\d{2}\.\d{2}\.\d{4} \d{2}:\d{2}:\d{2}/
  AMOUNT = /[+-] \d[\d ]*\.\d{2} \S+/
  ROW = /\A(\d{2}\.\d{2}\.\d{4}) (\d{2}:\d{2}:\d{2})\s+(\d+)\s+(.+?)\s{2,}(#{AMOUNT})\s+(#{AMOUNT})\s+(-?\s?[\d ]+\.\d{2}) ₽\z/
  CONTINUATION = /\A(?:#{STAMP})?\s*(\d+(?=\s|\z))?\s*(.*)\z/

  def recognized?
    source.pdf? && text.match?(/Справка о движении средств/) && text.match?(/озон банк/i)
  end

  def document
    period = text.match(/Период выписки:\s*(\d{2}\.\d{2}\.\d{4})\s*[–-]\s*(\d{2}\.\d{2}\.\d{4})/) || unreadable!("period")
    number = text[/лицевого счёта: №\s*(\d+)/, 1] || unreadable!("account number")
    holder = text[/Владелец:\s*(.+)$/, 1]&.strip

    StatementReader::Document.new(
      bank_key: "ozon",
      bank_name: "Ozon Банк",
      holder: holder,
      sections: [
        StatementReader::Section.new(
          number: number,
          kind: "depository",
          name: "Ozon Банк ·#{number.last(4)}",
          currency: "RUB",
          opening: figure("Входящий остаток"),
          closing: figure("Исходящий остаток"),
          total_in: figure("Итого зачислений за период"),
          total_out: figure("Итого списаний за период"),
          period_start: Date.strptime(period[1], "%d.%m.%Y"),
          period_end: Date.strptime(period[2], "%d.%m.%Y"),
          rows: rows(holder)
        )
      ]
    )
  end

  private
    def rows(holder)
      collected = []
      lines.each do |line|
        next if line.match?(/\A\s{60,}\d+\z/) # page number
        break if line.start_with?("Итого")

        if (match = line.match(ROW))
          collected << { date: match[1], time: match[2], reference: +match[3], words: [ match[4] ], amount: match[5], balance: match[7] }
        elsif collected.any? && (match = line.match(CONTINUATION))
          stamped = line.match?(/\A#{STAMP}/o)
          collected.last[:reference] << match[1] if stamped && match[1]
          collected.last[:words] << (stamped ? match[2] : line.strip)
        end
      end

      @cancelled = collected.filter_map { |row| remittance_key(row) if row[:words].first.start_with?("Отмена") }
      collected.reverse.map { |row| build_row(row, holder) }
    end

    def build_row(row, holder)
      description = squish(row[:words].join(" "))
      group = remittance_key(row)
      amount = decimal(row[:amount])
      remittance = description.match?(/KORONAPAY/i)
      fee = description.match?(/\A(Комиссия|Отмена комиссии)/)
      person = person_in(description)

      StatementReader::Row.new(
        date: Date.strptime(row[:date], "%d.%m.%Y"),
        time: row[:time],
        amount: amount,
        balance: decimal(row[:balance]),
        reference: row[:reference],
        name: name_for(description, remittance, fee, person),
        details: description,
        channel: channel_for(amount, group, fee, person, holder),
        group: group,
        fee: (true if fee),
        category_key: ("fees" if fee)
      )
    end

    def name_for(description, remittance, fee, person)
      cancelled = description.start_with?("Отмена")
      return "#{"Возврат: " if cancelled}Комиссия KoronaPay" if remittance && fee
      return "#{"Возврат: " if cancelled}Перевод через KoronaPay" if remittance
      return person if person
      return "Ozon" if description.match?(/на Платформе Ozon/i)

      description[/\AОплата товаров по карте \d+ сумма [\d.]+ в (.+?) дата/, 1] || description
    end

    # A cancelled remittance came back and never reached the other side.
    def channel_for(amount, group, fee, person, holder)
      return if fee
      return ("koronapay" if amount.negative? && @cancelled.exclude?(group)) if group

      "own" if person && same_person?(person, holder)
    end

    # The moment the card was charged, which a remittance, its fee and the
    # cancellation of either all repeat in their description.
    def remittance_key(row)
      description = squish(row[:words].join(" "))
      return unless description.match?(/KORONAPAY/i)

      "koronapay #{description[/время (\d{2}:\d{2}:\d{2})/, 1]} #{description[/дата ([\d -]+)/, 1].to_s.delete(" ")}"
    end

    # The column breaks long words, so "Александров ич" comes back in pieces.
    def person_in(description)
      name = description[/(?:Отправитель|Получатель)\s*:\s*(.+?)\.? Без НДС/, 1]
      name&.gsub(/ (ич|вич|евич|ович|на|вна|евна|овна)\b/, '\1')
    end

    # "Иван Сергеевич П" is how a bank abbreviates "Петров Иван Сергеевич".
    def same_person?(short, full)
      surname, *names = full.to_s.split
      return false if names.empty?

      short.delete(".").casecmp?("#{names.join(" ")} #{surname.first}")
    end

    def figure(label)
      amount = text[/#{label}:\s*(-?\s?[\d ]+\.\d{2})/, 1]
      decimal(amount) if amount
    end
end

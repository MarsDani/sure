# Revolut's account statement in Russian. Debits and credits differ only by
# column, and the columns move from page to page, so the direction is taken from
# the balance printed after each operation.
class StatementReader::Revolut < StatementReader::Base
  MONTHS = %w[янв фев мар апр мая июн июл авг сен окт ноя дек].freeze
  DATE = /\d{1,2} [а-я]+\.? \d{4}\s?г\./
  MONEY = /-?\d[\d ]*,\d{2}\s?[^\s\d]{1,3}|-?[^\s\d]{1,3}\s?\d[\d ]*,\d{2}/
  ROW = /\A\s*(#{DATE})\s+(#{DATE})\s+(\S.*?)\s{2,}(#{MONEY})\s+(#{MONEY})\z/
  DETAIL = /\A\s*(Получатель|Отправитель|Реквизиты|Карта|Комиссия|Курс[^:]*):\s*(.+?)(?:\s{2,}.*)?\z/
  FOOTER = /Сообщите об утере или краже карты/

  def recognized?
    source.pdf? && text.include?("Revolut Bank") && text.match?(/Выписка для [A-Z]{3}/)
  end

  def document
    StatementReader::Document.new(
      bank_key: "revolut",
      bank_name: "Revolut",
      holder: holder,
      sections: pages_by_currency.map { |currency, pages| section(currency, pages.join("\n")) }
    )
  end

  private
    # A family of currencies comes as one file, each with statements of its own.
    def pages_by_currency
      text.tr("\u00a0\u202f", "  ").split("\f").group_by { |page| page[/Выписка для ([A-Z]{3})/, 1] }.except(nil)
    end

    def section(currency, body)
      summary = body.match(/^\s*Итого\s+(#{MONEY})\s+(#{MONEY})\s+(#{MONEY})\s+(#{MONEY})\s*$/) || unreadable!("summary")
      # The turnover between them also counts declined operations.
      opening, _out, _in, closing = summary.captures.map { |amount| decimal(amount) }
      period = body.match(/Операции по счету с (\d.+?г\.) по (\d.+?г\.)/) || unreadable!("period")
      iban = body[/IBAN\s+([A-Z]{2}[\dA-Z]+)/, 1] || text[/IBAN\s+([A-Z]{2}[\dA-Z]+)/, 1] || unreadable!("IBAN")

      StatementReader::Section.new(
        number: iban,
        kind: "depository",
        name: "Revolut #{currency}",
        currency: currency,
        opening: opening,
        closing: closing,
        period_start: parse_date(period[1]),
        period_end: parse_date(period[2]),
        rows: rows(body, opening),
        skipped: pending_count(body)
      )
    end

    def rows(body, opening)
      balance = opening
      collected = []
      in_footer = false

      operations(body).each_line(chomp: true) do |line|
        in_footer = true if line.match?(FOOTER)
        in_footer = false if line.match?(/Выписка для/)
        next if in_footer

        if (match = line.rstrip.match(ROW))
          amount = decimal(match[4]).abs
          after = decimal(match[5])
          amount = -amount if balance - amount == after
          balance = after
          collected << { date: match[1], name: match[3], amount: amount, balance: after, details: {}, more: [] }
        elsif collected.any? && (match = line.match(DETAIL))
          collected.last[:details][match[1]] = match[2].strip
        elsif collected.any? && (match = line.match(/\A\s{20,}(\S.*?)(?:\s{2,}.*)?\z/)) && collected.last[:details].empty? &&
            !match[1].match?(/\A#{MONEY}\z/o) && !line.match?(/Остаток|средств|Дата выписки|Sucursal/)
          collected.last[:name] += " #{match[1]}"
        end
      end

      collected.map { |row| build_row(row) }
    end

    def build_row(row)
      name = squish(row[:name])
      details = row[:details]
      topup = name.match?(/\AПополнение счета .*с \*\d{4}/)
      fee = details["Комиссия"] ? decimal(details["Комиссия"][MONEY]) : 0
      own = own_transfer?(name, details)

      StatementReader::Row.new(
        date: parse_date(row[:date]),
        amount: row[:amount],
        balance: row[:balance],
        name: name.sub(/\AПлатеж от /, ""),
        details: [ name, *details.map { |label, value| "#{label}: #{value}" } ].join(". "),
        channel: topup ? "revolut_topup" : ("own" if own),
        # A top-up charges the card for Revolut's fee as well.
        foreign_amount: (row[:amount] + fee if topup)
      )
    end

    def own_transfer?(name, details)
      return true if name.match?(/инвестиционный счет|\AПополнение\z|\AОбменено на/i)
      return true if details["Реквизиты"].to_s.match?(/investment account/i)

      latin = holder.to_s.downcase
      latin.present? && [ name, details["Отправитель"], details["Получатель"] ].compact.any? { |value| value.downcase.include?(latin) }
    end

    # Between the operations' heading and the declined ones at the end.
    def operations(body)
      body.split(/Операции по счету с .*$/, 2).last.split(/Отклоненные операции/, 2).first
    end

    def pending_count(body)
      waiting = body[/В статусе ожидания с .*?(?=Операции по счету с)/m].to_s
      waiting.lines.count { |line| line.match?(/\A\s*#{DATE}\s+\S/o) }
    end

    def holder
      @holder ||= text[/^\s*([A-Z][A-Z'-]+(?: [A-Z][A-Z'-]+)+)\s*$/, 1]
    end

    def parse_date(string)
      day, month, year = string.match(/(\d{1,2}) ([а-я]+)\.? (\d{4})/).captures
      index = MONTHS.index { |name| month.start_with?(name) || (name == "мая" && month.start_with?("май")) }
      unreadable!("month #{month}") unless index

      Date.new(year.to_i, index + 1, day.to_i)
    end
end

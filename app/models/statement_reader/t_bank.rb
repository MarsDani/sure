# T-Bank's card statement ("Выписка по договору №"). It never prints the bank's
# name, so the contract line together with its balance block is the signature.
class StatementReader::TBank < StatementReader::Base
  DATE = /\d{2}\.\d{2}\.\d{2}/
  AMOUNT = /(?:[+-]\s?)?\d[\d ]*\.\d{2}/
  ROW = /\A\s*(#{DATE})(?:\s+(\d{2}:\d{2}))?\s+#{DATE}\s+(.+?)\s{2,}(#{AMOUNT}) (\S+)\s+(#{AMOUNT}) ₽\z/

  def recognized?
    source.pdf? && text.match?(/Выписка по договору №\s*\d+/) && text.match?(/Операции по карте №/)
  end

  def document
    opening, closing = lines.filter_map { |line| line[/Баланс на #{DATE}\s+(-?\s?[\d ]+\.\d{2}) ₽/o, 1] }.map { |amount| decimal(amount) }
    dates = text.scan(/Баланс на (#{DATE})/o).flatten.map { |date| parse_date(date) }
    unreadable!("balances") if closing.nil? || dates.empty?

    StatementReader::Document.new(
      bank_key: "tbank",
      bank_name: "Т-Банк",
      holder: text[/Операции по карте № \S+ (.+)$/, 1]&.strip,
      sections: [
        StatementReader::Section.new(
          number: text[/Выписка по договору №\s*(\d+)/, 1],
          kind: "depository",
          name: "Т-Банк ·#{text[/Операции по карте № [\d*]*\*(\d{4})/, 1]}",
          currency: "RUB",
          opening: opening,
          closing: closing,
          total_in: total("Поступления"),
          total_out: total("Расходы"),
          period_start: dates.min,
          period_end: dates.max,
          rows: rows
        )
      ]
    )
  end

  private
    def rows
      collected = []
      lines.each do |line|
        if (match = line.match(ROW))
          collected << { date: parse_date(match[1]), time: match[2], description: +match[3], amount: signed(match[6]) }
        elsif collected.any? && line.match?(/\A\s{20,}\S/) && !line.match?(/₽|\A\s*\d+\z/)
          collected.last[:description] << " " << line.strip
        elsif line.strip.empty?
          next
        end
      end
      collected.map { |row| build_row(**row) }
    end

    def build_row(date:, time:, description:, amount:)
      description = squish(description)
      StatementReader::Row.new(
        date: date,
        time: time,
        amount: amount,
        name: name_for(description),
        details: description,
        channel: channel_for(description),
        category_key: ("loan_payments" if description.match?(/Погашение Задолженности по Кредиту/i))
      )
    end

    def channel_for(description)
      case description
      when /\AВнутренний перевод/ then "own"
      when /\AПополнение/ then "unnamed"
      end
    end

    def name_for(description)
      case description
      when /\AПополнение/ then "Пополнение через СБП"
      when /\AВнутренний перевод/ then "Перевод между своими счетами"
      when /\AПогашение Задолженности по Кредиту/i then "Погашение кредита"
      when /\AОплата в (.+)\z/ then $1
      else description
      end
    end

    # Money in carries a plus; money out carries nothing.
    def signed(amount)
      value = decimal(amount).abs
      amount.start_with?("+") ? value : -value
    end

    def total(label)
      amount = text[/#{label}\s+(-?\s?[\d ]+\.\d{2}) ₽/, 1]
      decimal(amount).abs if amount
    end

    def parse_date(string)
      Date.strptime(string, "%d.%m.%y")
    end
end

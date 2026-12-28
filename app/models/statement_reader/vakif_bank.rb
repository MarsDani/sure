# VakıfBank's "Account Transactions". An operation's name may be wrapped onto
# the lines above and below the one that carries its figures.
class StatementReader::VakifBank < StatementReader::Base
  AMOUNT = /-?\d[\d.]*,\d{2}/
  ROW = /\A\s*(\d{2}\.\d{2}\.\d{4})\s+(\d{2}:\d{2})\s+(\d{10,})\s+(#{AMOUNT})\s+(#{AMOUNT})\s*(.*)\z/
  # Who pays out what was sent through KoronaPay, and what a transfer straight
  # from a foreign card to this one is called.
  KORONAPAY = /PAYPORTER|SENDER ÖDEME|GLOBAL ÖDEME/i
  CARD_REMITTANCE = /MoneySend/i

  def recognized?
    source.pdf? && text.include?("Account Transactions") && text.match?(/vakifbank\.com\.tr|Vakiflar Bankas/i)
  end

  def document
    iban = text[/IBAN\s*:\s*(TR[\d ]+\d)/, 1]&.delete(" ") || unreadable!("IBAN")
    range = text.match(/Date Range\s*:\s*(\d{2}\.\d{2}\.\d{4})\s*-\s*(\d{2}\.\d{2}\.\d{4})/) || unreadable!("period")
    unit = text[/Account Type\s*:\s*\S+\s+([A-Z]{2,3})\b/, 1]
    operations = rows

    StatementReader::Document.new(
      bank_key: "vakifbank",
      bank_name: "VakıfBank",
      holder: text[/Account Transactions\s+(\S.*)$/, 1]&.strip,
      sections: [
        StatementReader::Section.new(
          number: iban,
          kind: "depository",
          name: "VakıfBank ·#{iban.last(4)}",
          currency: { "TL" => "TRY" }.fetch(unit, unit || "TRY"),
          opening: operations.any? ? operations.first.balance - operations.first.amount : figure,
          closing: figure,
          period_start: Date.strptime(range[1], "%d.%m.%Y"),
          period_end: Date.strptime(range[2], "%d.%m.%Y"),
          rows: operations
        )
      ]
    )
  end

  private
    def rows
      collected = []
      prefix = nil

      lines.each do |line|
        if (match = line.match(ROW))
          collected << {
            date: match[1], time: match[2], reference: match[3], amount: match[4], balance: match[5],
            title: [ match[6].empty? ? prefix : match[6] ].compact, wrapped: match[6].empty?, words: []
          }
          prefix = nil
        elsif line.match?(/\A\s{90,}\S/)
          wrapped = collected.last if prefix.nil?
          if wrapped && wrapped[:wrapped] && wrapped[:words].empty?
            wrapped[:title] << line.strip
            wrapped[:wrapped] = false
          else
            prefix = line.strip
          end
        elsif line.match?(/\ADATE\s+HOUR|\A\s*Account (Transactions|No:)|\A\*\*\*|\Awww\./)
          prefix = nil
          collected.last[:closed] = true if collected.any?
        elsif collected.any? && !collected.last[:closed] && !line.strip.empty?
          collected.last[:words] << line.strip
        end
      end

      collected.map { |row| build_row(row) }
    end

    def build_row(row)
      title = squish(row[:title].join(" "))
      details = squish(row[:words].join(" "))
      amount = decimal(row[:amount])
      rate = details[/Kur \.\.:\s*([\d.,]+)/, 1]
      rate = decimal(rate) if rate
      tax = title.match?(/Transaction Tax/i)

      StatementReader::Row.new(
        date: Date.strptime(row[:date], "%d.%m.%Y"),
        time: "#{row[:time]}:00",
        amount: amount,
        balance: decimal(row[:balance]),
        # A purchase and the tax on it share one transaction id.
        reference: tax ? "#{row[:reference]}-tax" : row[:reference],
        name: name_for(title, details, tax),
        details: squish("#{title}. #{details}"),
        channel: channel_for(amount, title, details),
        group: row[:reference],
        fee: (true if tax),
        foreign_amount: ((amount.abs / rate).round(2) if rate&.positive?),
        category_key: tax ? "fees" : category_for_mcc(details[/Mcc:\s*(\d{4})/, 1])
      )
    end

    def channel_for(amount, title, details)
      if amount.positive?
        return "koronapay" if details.match?(KORONAPAY)
        return "card_remittance" if title.match?(CARD_REMITTANCE)
      end

      # Both ways: a declined top-up comes back under the same name.
      return "revolut_topup" if details.match?(/-Revolut\*\*/i)

      "wise_topup" if details.match?(/-Wise\s/i)
    end

    def name_for(title, details, tax)
      return "Налог на обмен валюты" if tax

      merchant = details[/ISLEM NO :\s*-(.+?)\s{0,}(?:[A-Z]{2}\*{4}|SAAT)/, 1]
      return clean_merchant(merchant) if merchant
      return "PayPorter" if details.match?(/PAYPORTER/i)
      return "KoronaPay" if details.match?(KORONAPAY)

      title
    end

    # "Revolut**5555* Dublin" and "MP**MERCADO VALENCIA"
    def clean_merchant(merchant)
      return "Revolut" if merchant.match?(/\ARevolut/i)
      return "Wise" if merchant.match?(/\AWise\b/i)

      squish(merchant.sub(/\A[A-Z]{2}\*+/, "").delete("*"))
    end

    def figure
      amount = text[/Balance\s*:\s*(#{AMOUNT})/o, 1] || unreadable!("balance")
      decimal(amount)
    end
end

# Reads a stored statement with the bank's own layout and works out which
# accounts it belongs to.
class AccountStatement::Recognition
  attr_reader :statement, :user

  def initialize(statement, user:)
    @statement = statement
    @user = user
  end

  # @return [String] the statement's reading_status
  def run
    document = StatementReader.read(statement.original_file.download, filename: statement.filename)
    return finish("unknown") unless document
    return reject(document) if document.sections.any? { |section| section.checkable? && !section.verified? }

    store(document)
    finish("read")
  rescue StatementReader::UnreadableError, ArgumentError => e
    log(e.message)
    finish("unreadable")
  end

  # Suggests accounts again, for a statement that still waits for an answer.
  def match_accounts
    sections = statement.sections.reload.to_a
    matches = StatementSection::Matcher.new(statement, sections: sections, accounts: Account.writable_by(user).visible.where(family: statement.family)).matches

    matches.each do |section, match|
      section.update!(decision: match.decision, account: match.account, match_reason: match.reason, match_count: match.count)
    end
  end

  # Nothing left to ask: every account was confirmed with an earlier statement.
  def settled?
    statement.reading_read? && statement.sections.any? && statement.sections.all?(&:matched_by_number?)
  end

  private
    def store(document)
      AccountStatement.transaction do
        statement.sections.destroy_all
        statement.update!(
          bank_key: document.bank_key,
          bank_name: document.bank_name,
          institution_name_hint: document.bank_name,
          period_start_on: document.sections.filter_map(&:period_start).min,
          period_end_on: document.sections.filter_map(&:period_end).max,
          currency: document.sections.first.currency
        )
        document.sections.each.with_index { |section, position| create_section(section, position) }
        match_accounts
      end
    end

    def create_section(section, position)
      statement.sections.create!(
        position: position,
        number: section.number,
        kind: section.kind,
        name: section.name,
        currency: section.currency,
        opened_on: section.opened_on,
        period_start_on: section.period_start,
        period_end_on: section.period_end,
        opening_balance: section.opening,
        closing_balance: section.closing,
        verified: section.verified?,
        auxiliary: section.auxiliary,
        skipped_count: section.skipped,
        rows: section.rows.map(&:to_h)
      )
    end

    def reject(document)
      statement.update!(bank_key: document.bank_key, bank_name: document.bank_name)
      log("operations don't add up to the bank's figures")
      finish("unreadable")
    end

    def finish(status)
      statement.update!(reading_status: status)
      status
    end

    # Without the file's contents: they are the user's finances.
    def log(reason)
      DebugLogEntry.capture(
        category: "import",
        level: "warn",
        message: "Statement could not be read: #{reason}",
        source: self.class.name,
        family: statement.family,
        metadata: { statement_id: statement.id, bank_key: statement.bank_key }
      )
    end
end

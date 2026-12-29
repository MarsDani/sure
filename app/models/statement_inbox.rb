# Every statement a user may see, sorted by what it needs next, and the steps
# that move one along.
class StatementInbox
  Upload = Data.define(:started, :duplicates, :rejected)

  NEW_ACCOUNT = "new"
  IGNORED = "skip"
  MAIN_ACCOUNT = "main"

  attr_reader :user, :error

  def initialize(user)
    @user = user
  end

  # @param files [Array<#read>] uploaded files
  # @return [Upload] statements loading already, names of files loaded before,
  #   names of files that are no statement
  def add(files)
    duplicates, rejected = [], []

    statements = files.filter_map do |file|
      AccountStatement.create_from_prepared_upload!(family: family, account: nil, prepared_upload: AccountStatement.prepare_upload!(file))
    rescue AccountStatement::DuplicateUploadError => e
      # Uploaded again because nothing came of it the first time.
      next e.statement if waiting_again?(e.statement)

      duplicates << file.original_filename
      nil
    rescue AccountStatement::InvalidUploadError, ActiveRecord::RecordInvalid
      rejected << file.original_filename
      nil
    end

    Upload.new(started: statements.select { |statement| read_statement(statement) }, duplicates: duplicates, rejected: rejected)
  end

  def read_unread
    unread.each { |statement| read_statement(statement) }
  end

  # @param answers [Hash] section id => { "target" => account id, "new",
  #   "main" or "skip", "balance" => the balance of a new account }
  # @return [Boolean] false, with `error` set, when an answer is missing;
  #   nothing is loaded then
  def import(answers)
    chosen = to_confirm.select { |statement| statement.sections.any? { |section| answers.key?(section.id) } }

    AccountStatement.transaction do
      chosen.each { |statement| statement.sections.each { |section| decide(section, answers[section.id].to_h) } }
      raise ActiveRecord::Rollback if error
    end
    return false if error

    chosen.each { |statement| start(statement) unless statement.sections.all?(&:skipped?) }
    true
  end

  def unread = statements.select { |statement| statement.reading_status.nil? }

  # Understood, but the user has yet to say where it goes.
  def to_confirm = statements.select { |statement| statement.reading_read? && idle?(statement) }

  # The bank isn't one of the known ones, or its figures don't add up.
  def not_understood = statements.select { |statement| statement.reading_unknown? || statement.reading_unreadable? }

  def in_progress = statements.select { |statement| statement.statement_import&.importing? || statement.statement_import&.reverting? }

  def failed = statements.select { |statement| statement.statement_import&.failed? }

  def loaded = statements.select { |statement| statement.statement_import&.complete? || statement.statement_import&.revert_failed? }

  def empty? = statements.empty?

  # Accounts a section may be sent to.
  def accounts_for(section)
    accounts.select { |account| section.accepts?(account) }
  end

  def transfers_to_review
    ids = Transaction.joins(:entry).where(entries: { account_id: accounts.map(&:id) }).select(:id)
    Transfer.pending.where(inflow_transaction_id: ids, outflow_transaction_id: ids).count
  end

  private
    def family = user.family

    def statements
      @statements ||= AccountStatement.readable_by(user)
        .with_attached_original_file
        .includes(:statement_import, :pdf_imports, sections: :account)
        .ordered
        .to_a
    end

    def accounts
      @accounts ||= Account.writable_by(user).visible.where(family: family).alphabetically.to_a
    end

    def idle?(statement)
      statement.statement_import.nil? || statement.statement_import.pending? || statement.statement_import.failed?
    end

    def waiting_again?(statement)
      AccountStatement.readable_by(user).exists?(statement.id) && idle?(statement)
    end

    # @return [Boolean] whether loading began without a question
    def read_statement(statement)
      recognition = AccountStatement::Recognition.new(statement, user: user)

      if recognition.run == "unknown"
        PdfImport::Autopilot.start_imports_for([ statement ])
        false
      elsif recognition.settled?
        start(statement)
      else
        false
      end
    end

    def start(statement)
      return false if statement.sections.all?(&:skipped?)

      StatementImport.start!(statement, user: user)
      true
    rescue StatementImport::AlreadyLoadedError
      false
    end

    def decide(section, answer)
      case target = answer["target"]
      when IGNORED
        section.update!(decision: "ignored", account: nil, stated_balance: nil)
      when MAIN_ACCOUNT
        return @error ||= I18n.t("statements.import.account_missing", account: section.name) unless section.auxiliary? && section.main_section

        section.update!(decision: "joined", account: nil, stated_balance: nil)
      when NEW_ACCOUNT
        section.assign_attributes(decision: "new_account", account: nil, stated_balance: answer["balance"].presence&.to_d)
        @error ||= I18n.t("statements.import.balance_missing", account: section.name) if section.needs_balance?
        section.save!
      else
        account = accounts_for(section).find { |candidate| candidate.id == target }
        return @error ||= I18n.t("statements.import.account_missing", account: section.name) unless account

        section.update!(decision: "existing", account: account, stated_balance: nil)
      end
    end
end

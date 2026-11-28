# Takes a statement from upload to published transactions without a review
# step, but only when nothing about it is uncertain: the statement points at
# one account clearly enough, and every extracted row is valid. Anything less
# stays in the review screen exactly as without the autopilot, so a wrong
# guess costs a click rather than wrong data.
#
# Rows that are already on the account are reconciled rather than imported
# again (PdfImport#partition_already_recorded), and transfers between the
# family's accounts, including cross-currency ones, are paired by the family
# sync that publishing triggers (Family::AutoTransferMatchable).
class PdfImport::Autopilot
  # AccountMatcher scores institution 0.45, account name 0.25, last digits
  # 0.25 and currency 0.05. 0.7 needs the institution plus the account name
  # or its last digits, so a bank match alone never links an account.
  AUTO_LINK_CONFIDENCE = "0.7".to_d

  class << self
    def enabled?
      Setting.statement_autopilot
    end

    # Starts AI extraction for freshly uploaded PDF statements. Returns the
    # imports that were queued.
    def start_imports_for(statements)
      return [] unless enabled?

      statements.select { |statement| startable?(statement) }.filter_map do |statement|
        import = PdfImport.create_from_statement!(statement: statement)
        import if import.process_with_ai_later
      end
    end

    private
      def startable?(statement)
        statement.pdf? && Ai.availability(:extract_pdf, family: statement.family).available?
      end
  end

  attr_reader :import

  def initialize(import)
    @import = import
  end

  # Returns what happened, for logs and tests: :disabled, :not_ready,
  # :needs_account, :needs_review, :published or :error.
  def run
    return :disabled unless self.class.enabled?

    import.reload
    return :not_ready unless import.pending? && import.statement_with_transactions? && import.rows_count.positive?

    link_account unless import.account
    return :needs_account unless import.account
    return :needs_review unless import.publishable?

    import.publish_later
    :published
  rescue Import::MaxRowCountExceededError
    :needs_review
  rescue StandardError => e
    DebugLogEntry.capture(
      category: "import",
      level: "error",
      message: "PdfImport::Autopilot failed: #{e.class.name}",
      source: "pdf_import_autopilot",
      family: import.family,
      metadata: { import_id: import.id }
    )
    :error
  end

  private
    def link_account
      statement = import.account_statement
      return unless statement

      statement.reload
      statement.assign_account_match
      statement.save!

      account = statement.suggested_account
      confidence = statement.match_confidence
      return unless account && confidence && confidence >= AUTO_LINK_CONFIDENCE

      import.assign_account!(account)
      import.reload
    end
end

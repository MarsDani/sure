# The one page for getting data in: drop the files, check which accounts they
# go to, see what came of it.
class StatementsController < ApplicationController
  before_action :ensure_statement_manager!
  before_action :set_statement, only: %i[undo destroy]
  before_action :require_writable_accounts!, only: %i[undo destroy]

  def index
    @inbox = StatementInbox.new(Current.user)
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t(".title"), nil ] ]
  end

  def create
    files = Array(params.dig(:statements, :files)).select { |file| file.respond_to?(:read) }
    return redirect_to(statements_path, alert: t(".no_files")) if files.empty?

    upload = StatementInbox.new(Current.user).add(files)
    redirect_to statements_path, notice: upload_notice(upload), alert: upload_alert(upload)
  end

  # Looks again at files that are stored but not understood yet.
  def read
    StatementInbox.new(Current.user).read_unread
    redirect_to statements_path
  end

  # Loads every file the form has an answer for.
  def import
    inbox = StatementInbox.new(Current.user)
    answers = params.fetch(:sections, {}).to_unsafe_h.transform_values { |answer| answer.to_h.slice("target", "balance") }

    if inbox.import(answers)
      redirect_to statements_path
    else
      redirect_to statements_path, alert: inbox.error
    end
  end

  def undo
    import = @statement.statement_import
    import.revert_later if import&.revertable?
    redirect_to statements_path
  end

  def destroy
    if @statement.destroy
      redirect_to statements_path, notice: t(".success")
    else
      redirect_to statements_path, alert: t(".failure")
    end
  end

  private
    def set_statement
      @statement = AccountStatement.readable_by(Current.user).find(params[:id])
    end

    def ensure_statement_manager!
      return if AccountStatement.statement_manager?(Current.user)

      redirect_to accounts_path, alert: t("accounts.not_authorized")
    end

    def require_writable_accounts!
      account_ids = [ @statement.account_id, *@statement.sections.pluck(:account_id) ].compact.uniq
      return if Account.writable_by(Current.user).where(id: account_ids).count == account_ids.size

      redirect_to statements_path, alert: t("accounts.not_authorized")
    end

    def upload_notice(upload)
      t("statements.create.loading", count: upload.started.size) if upload.started.any?
    end

    def upload_alert(upload)
      [
        (t("statements.create.duplicates", files: upload.duplicates.to_sentence, count: upload.duplicates.size) if upload.duplicates.any?),
        (t("statements.create.rejected", files: upload.rejected.to_sentence, count: upload.rejected.size) if upload.rejected.any?)
      ].compact.join(" ").presence
    end
end

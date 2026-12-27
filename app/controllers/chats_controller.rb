class ChatsController < ApplicationController
  include ActionView::RecordIdentifier
  include RequiresAiConsent

  before_action :set_chat, only: [ :show, :edit, :update, :destroy, :retry ]
  before_action :guard_create_ai_enabled, only: :create
  before_action :guard_retry_ai_enabled, only: :retry

  def index
    @chat = nil # override application_controller default behavior of setting @chat to last viewed chat
    @chats = Current.user.chats.order(created_at: :desc)
  end

  def show
    set_last_viewed_chat(@chat)
  end

  def new
    @chat = Current.user.chats.new(
      title: t(".default_title", timestamp: Time.current.strftime("%Y-%m-%d %H:%M"))
    )
    # "Dig in with AI" prefills the message so the user can edit it before sending.
    # Same account check as InsightsController, so a hidden insight stays hidden.
    @insight = Current.family.insights.about_shared_accounts.find_by(id: params[:insight_id]) if params[:insight_id]
    @message_hint = case params[:topic]
    when "wealth_plan" then wealth_plan_prompt
    when "watchlist" then watchlist_prompt
    end
  end

  def create
    @chat = Current.user.chats.start!(chat_params[:content], model: chat_params[:ai_model])
    set_last_viewed_chat(@chat)
    redirect_to chat_path(@chat, thinking: true)
  end

  def edit
  end

  def update
    @chat.update!(chat_params)

    respond_to do |format|
      format.html { redirect_back_or_to chat_path(@chat), notice: t(".success") }
      format.turbo_stream { render turbo_stream: turbo_stream.replace(dom_id(@chat, :title), partial: "chats/chat_title", locals: { chat: @chat }) }
    end
  end

  def destroy
    @chat.destroy
    clear_last_viewed_chat

    redirect_to chats_path, notice: t(".notice")
  end

  def retry
    @chat.retry_last_message!
    redirect_to chat_path(@chat)
  end

  private
    def set_chat
      @chat = Current.user.chats.find(params[:id])
    end

    def set_last_viewed_chat(chat)
      Current.user.update!(last_viewed_chat: chat)
    end

    def clear_last_viewed_chat
      Current.user.update!(last_viewed_chat: nil)
    end

    def chat_params
      params.require(:chat).permit(:title, :content, :ai_model)
    end

    def guard_create_ai_enabled
      redirect_unless_ai_enabled(chats_path)
    end

    def guard_retry_ai_enabled
      redirect_unless_ai_enabled(chat_path(@chat))
    end

    # The watchlist's profile cards ask how its securities suit one way of investing.
    def watchlist_prompt
      profile = InvestmentProfile.find(params[:profile])
      return unless profile

      t("watched_securities.prompt",
        profile: t("watched_securities.profiles.#{profile.key}.name"),
        description: t("watched_securities.profiles.#{profile.key}.description"))
    end

    # The dashboard's wealth card asks for advice on this month's figures, so the
    # chat opens with them filled in for the user to edit before sending.
    def wealth_plan_prompt
      plan = Family::WealthPlan.new(
        income_statement: Current.family.income_statement,
        balance_sheet: Current.family.balance_sheet,
        period: Period.current_month
      )
      return unless plan.available?

      money = ->(amount) { Money.new(amount, plan.currency).format }
      t("pages.dashboard.wealth_plan.dig_in_prompt",
        income: money.(plan.monthly_income),
        expenses: money.(plan.monthly_expenses),
        surplus: money.(plan.monthly_surplus),
        rate: (plan.savings_rate * 100).round,
        net_worth: money.(plan.net_worth))
    end
end

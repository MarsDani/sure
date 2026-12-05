# frozen_string_literal: true

class AccountStatement::AccountMatcher
  Match = Struct.new(:account, :confidence, keyword_init: true)

  MINIMUM_CONFIDENCE = "0.35".to_d
  INSTITUTION_WEIGHT = "0.45".to_d
  NAME_WEIGHT = "0.25".to_d
  LAST4_WEIGHT = "0.25".to_d
  CURRENCY_WEIGHT = "0.05".to_d
  # A document whose bank, kind and currency leave exactly one of the family's
  # accounts is as good as named.
  ONLY_CANDIDATE_WEIGHT = "0.25".to_d
  CONTRACT_DATE_WEIGHT = "0.25".to_d
  BALANCE_WEIGHT = "0.2".to_d
  LEARNED_NUMBER_WEIGHT = "0.25".to_d

  ACCOUNT_KIND_TYPES = {
    "credit_card" => %w[CreditCard],
    "loan" => %w[Loan]
  }.freeze

  attr_reader :statement

  def initialize(statement)
    @statement = statement
  end

  def best_match
    self.class.best_match(
      family: statement.family,
      institution_hint: statement.institution_name_hint,
      account_name_hint: statement.account_name_hint,
      account_last4_hint: statement.account_last4_hint,
      currency: statement.statement_currency,
      document: AccountStatement::DocumentProfile.from_output(statement.sanitized_parser_output),
      exclude_statement_id: statement.id
    )
  end

  class << self
    # Hint-based entry point so callers that hold statement metadata without an
    # AccountStatement row (e.g. per-account reconciliation entries extracted
    # from a multi-account PDF) score against the same rules.
    #
    # `exclude_account_ids` lets a caller resolving several accounts out of one
    # document avoid handing the same account to two different entries.
    #
    # `document` is what the statement's own text says about its bank, kind
    # and currency (AccountStatement::DocumentProfile). Accounts of another
    # kind or currency are then left out, and the document's contract dates,
    # amounts and account digits are compared with each remaining account.
    def best_match(family:, institution_hint: nil, account_name_hint: nil, account_last4_hint: nil, currency: nil, exclude_account_ids: [], document: nil, exclude_statement_id: nil)
      return nil if family.blank?

      institution_hint = normalize_hint(institution_hint)
      account_name_hint = normalize_hint(account_name_hint)
      account_last4_hint = normalize_hint(account_last4_hint)

      return nil if institution_hint.blank? && account_name_hint.blank? && account_last4_hint.blank? && document&.institution_key.blank?

      excluded = Array.wrap(exclude_account_ids).compact
      learned_account_ids = learned_account_ids_for(family, account_last4_hint, exclude_statement_id)

      scored = family.accounts.visible.to_a.filter_map do |account|
        next if excluded.include?(account.id)
        next unless compatible_with_document?(account, document)

        institution_matched = institution_matches?(account, institution_hint, document)
        confidence = confidence_for(
          account,
          institution_matched: institution_matched,
          account_name_hint: account_name_hint,
          account_last4_hint: account_last4_hint,
          currency: currency
        )
        confidence += document_confidence_for(account, document) if document
        confidence += LEARNED_NUMBER_WEIGHT if learned_account_ids.include?(account.id)

        [ account, confidence, institution_matched ]
      end

      if document && (document.account_kind.present? || document.currency.present?)
        same_bank = scored.select { |_account, _confidence, institution_matched| institution_matched }
        same_bank.first[1] += ONLY_CANDIDATE_WEIGHT if same_bank.one?
      end

      candidates = scored.filter_map do |account, confidence, _institution_matched|
        confidence = [ confidence, 1.to_d ].min
        next if confidence < MINIMUM_CONFIDENCE

        Match.new(account: account, confidence: confidence.round(4))
      end

      ranked = candidates.sort_by { |match| -match.confidence }
      best = ranked.first
      return nil if best.nil?

      # Two accounts the hints cannot tell apart (identical names at the same
      # institution) would otherwise resolve to whichever the scan reached
      # first. Refuse to guess instead.
      if ranked.length > 1 && ranked[1].confidence == best.confidence
        Rails.logger.warn("AccountStatement::AccountMatcher found equally confident candidates; refusing to guess")
        return nil
      end

      best
    end

    private

      def confidence_for(account, institution_matched:, account_name_hint:, account_last4_hint:, currency:)
        score = 0.to_d
        score += INSTITUTION_WEIGHT if institution_matched

        if account_name_hint.present?
          score += NAME_WEIGHT if account.name.to_s.downcase.include?(account_name_hint)
        end

        if account_last4_hint.present?
          score += LAST4_WEIGHT if account_sensitive_match_text(account).include?(account_last4_hint)
        end

        score += CURRENCY_WEIGHT if currency.present? && currency == account.currency
        score
      end

      # The hint appears in the account's name or institution, or both name
      # the same bank in different spellings ("Альфа-Банк" and "KK (Альфа)").
      def institution_matches?(account, institution_hint, document)
        text = account_text(account)
        return true if institution_hint.present? && text.include?(institution_hint)

        bank = document&.institution_key ||
          AccountStatement::DocumentProfile.institution_key_for_account_text(institution_hint)
        bank.present? && AccountStatement::DocumentProfile.institution_key_for_account_text(text) == bank
      end

      def compatible_with_document?(account, document)
        return true if document.nil?
        return false if document.currency.present? && account.currency != document.currency

        case document.account_kind
        when nil then true
        when "depository" then account.classification == "asset"
        else ACCOUNT_KIND_TYPES.fetch(document.account_kind, []).include?(account.accountable_type)
        end
      end

      def document_confidence_for(account, document)
        score = 0.to_d
        name = account.name.to_s

        if document.contract_dates.any? { |date| name.include?(date.strftime("%d.%m.%Y")) || name.include?(date.strftime("%d.%m.%y")) }
          score += CONTRACT_DATE_WEIGHT
        end

        balance = account.balance&.to_d&.abs
        score += BALANCE_WEIGHT if balance&.positive? && document.amounts.any? { |amount| amount == balance }
        score
      end

      # Accounts that earlier statements with the same account digits were
      # linked to, so a bank's second statement finds the account the first
      # one was filed under.
      def learned_account_ids_for(family, account_last4_hint, exclude_statement_id)
        return [] unless account_last4_hint.to_s.match?(/\A\d{4}\z/)

        family.account_statements
          .where(account_last4_hint: account_last4_hint)
          .where.not(account_id: nil)
          .where.not(id: exclude_statement_id)
          .distinct
          .pluck(:account_id)
      end

      def normalize_hint(value)
        value.to_s.downcase.squish.presence
      end

      def account_text(account)
        [
          account.name,
          account.institution_name,
          account.institution_domain
        ].compact.join(" ").downcase
      end

      def account_sensitive_match_text(account)
        # Exclude user-controlled account notes from matching hints. Statement
        # matching should use conservative account metadata, not free-form prose
        # that can accidentally manufacture a last-four match.
        [
          account.name,
          account.institution_name
        ].compact.join(" ").downcase
      end
  end
end

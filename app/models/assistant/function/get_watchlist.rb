class Assistant::Function::GetWatchlist < Assistant::Function
  class << self
    def name
      "get_watchlist"
    end

    def description
      <<~INSTRUCTIONS
        Returns the shares and funds on the user's watchlist, with how each has
        behaved according to its stored daily prices: returns over 1 month, 3
        months and 1 year, annualized volatility, deepest fall within a year and
        distance from its 200-day average.

        `profiles` says how that past behaviour suits each way of investing
        (moderate, long_term, aggressive): the fit and the checks behind it. They
        describe the past and don't predict returns. A null figure means there is
        too little price history.

        Use it with get_holdings and get_balance_sheet when the user asks how a
        security would fit their portfolio and their debts.
      INSTRUCTIONS
    end
  end

  def call(params = {})
    items = family.watched_securities.includes(:security).sort_by { |item| item.security.ticker }

    {
      as_of: Date.current.iso8601,
      securities: items.map do |item|
        {
          ticker: item.security.ticker,
          name: item.security.name,
          exchange: item.security.exchange_operating_mic,
          performance: item.performance.to_h,
          profiles: InvestmentProfile.all.to_h { |profile| [ profile.key, profile_result(profile, item.performance) ] }
        }
      end
    }
  end

  private
    def profile_result(profile, performance)
      {
        fit: profile.fit(performance),
        checks: profile.checks(performance).to_h { |check| [ check.key, check.passed ] }
      }
    end
end

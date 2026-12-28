require "test_helper"

class StatementSection::MatcherTest < ActiveSupport::TestCase
  setup do
    @user = users(:empty)
    @family = @user.family
    @statement = @family.account_statements.new(
      filename: "a.pdf", byte_size: 1, checksum: "x", content_type: "application/pdf", currency: "RUB", bank_key: "ozon", bank_name: "Ozon Банк"
    )
    @statement.save!(validate: false)
  end

  test "a number seen before settles it" do
    account = account_named("Anything")
    @family.bank_account_numbers.create!(bank_key: "ozon", number: "123", currency: "RUB", account: account)

    assert_equal [ "existing", account, "number" ], match(section(number: "123"))
  end

  test "remembers that an account is not to be loaded" do
    @family.bank_account_numbers.create!(bank_key: "ozon", number: "123", currency: "RUB")

    assert_equal [ "ignored", nil, "number" ], match(section(number: "123"))
  end

  test "finds the account that already holds the same operations" do
    account_named("Ozon")
    account = account_named("Other name")
    days = (1..6).map { |day| Date.new(2026, 3, day) }
    days.each { |date| account.entries.create!(date: date, amount: 10 * date.day, currency: "RUB", name: "x", entryable: Transaction.new) }

    assert_equal [ "existing", account, "operations" ], match(section(rows: days.map { |date| { date: date.iso8601, amount: (-10 * date.day).to_s, name: "y" } }))
  end

  test "offers the only account of the bank and none when there are two" do
    account = account_named("Ozon")
    assert_equal [ "existing", account, "only_one" ], match(section)

    account_named("Озон второй")
    assert_equal [ "new_account", nil, nil ], match(section)
  end

  test "never offers an account of another currency or kind" do
    account_named("Ozon", currency: "EUR")
    account_named("Ozon", accountable: CreditCard.new)

    assert_equal [ "new_account", nil, nil ], match(section)
  end

  test "never offers an account the user may not write to" do
    account_named("Ozon")
    matches = StatementSection::Matcher.new(@statement, sections: [ found = section ], accounts: Account.none).matches

    assert_equal "new_account", matches[found].decision
  end

  private
    def match(section)
      matches = StatementSection::Matcher.new(@statement, sections: [ section ], accounts: @family.accounts).matches
      matches[section].then { |found| [ found.decision, found.account, found.reason ] }
    end

    def section(number: "999", rows: [])
      @position = @position.to_i + 1
      @statement.sections.create!(
        position: @position, number: number, kind: "depository", name: "Ozon ·0999", currency: "RUB", rows: rows,
        period_start_on: Date.new(2026, 3, 1), period_end_on: Date.new(2026, 3, 31)
      )
    end

    def account_named(name, currency: "RUB", accountable: Depository.new)
      @family.accounts.create!(name: name, currency: currency, balance: 0, accountable: accountable, owner: @user)
    end
end

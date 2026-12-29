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

  test "a few equal sums don't make another bank's account a match" do
    account = account_named("Т-Банк")
    days = (1..6).map { |day| Date.new(2026, 3, day) }
    days.each { |date| account.entries.create!(date: date, amount: 10, currency: "RUB", name: "x", entryable: Transaction.new) }

    assert_equal [ "new_account", nil, nil ], match(section(rows: days.map { |date| { date: date.iso8601, amount: "-10", name: "y" } }))
  end

  test "a few equal sums among many aren't enough" do
    account = account_named("Card")
    rows = (1..20).map { |day| { date: Date.new(2026, 3, day).iso8601, amount: (-day).to_s, name: "y" } }
    (1..20).each { |day| account.entries.create!(date: Date.new(2026, 3, day), amount: day <= 6 ? day : 500, currency: "RUB", name: "x", entryable: Transaction.new) }

    assert_equal [ "new_account", nil, nil ], match(section(rows: rows))
  end

  test "finds loans whose accounts carry a slightly different date or a wrong year" do
    @statement.update_columns(bank_key: "alfa", bank_name: "Альфа-Банк")
    accounts = { "КН 02.08.2026" => 210_100, "КН 18.09.2026" => 60_200, "КН 21.07.2024" => 30_500, "КН 27.06.2024" => 900_000 }.to_h do |name, balance|
      [ name, account_named(name, accountable: Loan.new, balance: balance) ]
    end
    other_bank = account_named("КН 19.04.2026", accountable: Loan.new, balance: 90_000, institution_name: "Т-Банк")

    contracts = [ [ 2026, 7, 31 ], [ 2026, 9, 17 ], [ 2024, 5, 21 ], [ 2026, 6, 25 ] ].map { |date| section(kind: "loan", opened_on: Date.new(*date), number: date.join) }
    matches = StatementSection::Matcher.new(@statement, sections: contracts, accounts: @family.accounts).matches

    assert_equal accounts.values, contracts.map { |contract| matches[contract].account }
    assert_not_includes matches.values.map(&:account), other_bank
  end

  test "a service account follows the main one" do
    main = section(number: "1")
    service = section(number: "2", auxiliary: true)
    @statement.sections.reload
    matches = StatementSection::Matcher.new(@statement, sections: @statement.sections.to_a, accounts: @family.accounts).matches

    assert_equal %w[new_account joined], matches.values_at(*@statement.sections).map(&:decision)
    assert_equal main, service.main_section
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

    def section(number: "999", rows: [], kind: "depository", **attributes)
      @position = @position.to_i + 1
      @statement.sections.create!(
        position: @position, number: number, kind: kind, name: "Ozon ·0999", currency: "RUB", rows: rows,
        period_start_on: Date.new(2026, 3, 1), period_end_on: Date.new(2026, 3, 31), **attributes
      )
    end

    def account_named(name, currency: "RUB", accountable: Depository.new, balance: 0, **attributes)
      @family.accounts.create!(name: name, currency: currency, balance: balance, accountable: accountable, owner: @user, **attributes)
    end
end

require "test_helper"

class Family::RecategorizerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @user.update_columns(locale: "ru")
    @account = @family.accounts.create!(name: "Revolut", currency: "EUR", balance: 0, accountable: Depository.new, owner: @user)
    Ai.stubs(:available?).returns(false)
  end

  test "puts old operations where their shop belongs, creating what is missing" do
    shops = { "Carrefour" => "Продукты", "Glovo*12SEP VSTJP1AL*BARCELONA" => "Доставка", "Estanco" => "Табак", "Комиссия KoronaPay" => "Комиссии" }
    transactions = shops.keys.index_with { |name| operation(name) }

    assert_equal 4, recategorize

    shops.each { |name, category| assert_equal category, transactions[name].reload.category.name }
    assert_equal "Еда и напитки", transactions["Carrefour"].category.parent.name
  end

  test "uses the family's own category whatever it is called" do
    own = @family.categories.create!(name: "Супермаркеты", color: "#000000", lucide_icon: "store")
    transaction = operation("Mercadona")

    recategorize

    assert_equal own, transaction.reload.category
    assert_equal 1, @family.categories.count
  end

  test "leaves alone what the user chose" do
    gifts = @family.categories.create!(name: "Подарки", color: "#000000", lucide_icon: "gift")
    transaction = operation("Carrefour", category: gifts, locked_attributes: { "category_id" => Time.current })

    assert_equal 0, recategorize
    assert_equal gifts, transaction.reload.category
  end

  test "corrects an automatic guess and changes nothing the second time" do
    guess = @family.categories.create!(name: "Прочее", color: "#000000", lucide_icon: "shapes")
    transaction = operation("Estanco", category: guess)

    assert_equal 1, recategorize
    assert_equal "Табак", transaction.reload.category.name
    assert_equal 0, recategorize
  end

  test "leaves transfers without a category" do
    transaction = operation("Glovo", kind: "funds_movement")

    recategorize

    assert_nil transaction.reload.category
  end

  test "takes what the statement knew about an unknown shop" do
    transaction = operation("Bodega Sol")
    statement_with([ { date: "2026-03-05", amount: "-10.0", name: "Bodega Sol", category_key: "food_and_drink" } ])

    recategorize

    assert_equal "Еда и напитки", transaction.reload.category.name
  end

  test "recognizes rent by the purpose of a transfer to a person" do
    noted = operation("To Maria Garcia", notes: "Реквизиты: Para alquilar apartamentos")
    recorded_earlier = operation("Maria Garcia", amount: 900)
    car = operation("To Juan", notes: "Alquiler de coche")
    statement_with([ { date: "2026-03-05", amount: "-900.0", name: "To Maria Garcia", details: "Alquiler marzo" } ])

    recategorize

    assert_equal [ "Аренда", "Аренда", nil ], [ noted, recorded_earlier, car ].map { |transaction| transaction.reload.category&.name }
  end

  test "asks Claude about the rest once" do
    Ai.stubs(:available?).returns(true)
    unknown = operation("Sadashiv")
    operation("Carrefour")

    AutoCategorizeJob.expects(:perform_later).with(@family, transaction_ids: [ unknown.id ]).once
    2.times { recategorize }

    assert_operator @family.categories.count, :>=, Category::Directory::MIN_CATEGORIES
  end

  private
    def recategorize
      Family::Recategorizer.new(@family).run
    end

    def statement_with(rows)
      statement = @family.account_statements.new(filename: "a.pdf", byte_size: 1, checksum: "x", content_type: "application/pdf", currency: "EUR")
      statement.save!(validate: false)
      statement.sections.create!(position: 0, number: "1", kind: "depository", name: "Revolut", currency: "EUR", account: @account, decision: "existing", rows: rows)
    end

    def operation(name, notes: nil, amount: 10, **attributes)
      Transaction.create!(entry: Entry.new(account: @account, name: name, notes: notes, date: Date.new(2026, 3, 5), amount: amount, currency: "EUR"), **attributes)
    end
end

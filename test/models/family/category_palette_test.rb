require "test_helper"

class Family::CategoryPaletteTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:dylan_family)
    @palette = Family::CategoryPalette.new(@family)
  end

  test "colors every top-level category from the palette and subcategories follow their parent" do
    @palette.apply!

    @family.categories.where(parent_id: nil).each do |category|
      assert_includes Family::CategoryPalette::COLORS, category.reload.color
    end
    assert_equal categories(:food_and_drink).reload.color, categories(:subcategory).reload.color
  end

  test "the busiest category gets the first color, counting its subcategories" do
    account = accounts(:depository)
    20.times { create_transaction(account: account, category: categories(:subcategory), amount: 10) }

    @palette.apply!

    assert_equal Family::CategoryPalette::COLORS.first, categories(:food_and_drink).reload.color
  end

  test "a second run changes nothing" do
    @palette.apply!

    assert_equal 0, Family::CategoryPalette.new(@family).apply!
  end
end

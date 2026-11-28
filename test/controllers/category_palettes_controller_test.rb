require "test_helper"

class CategoryPalettesControllerTest < ActionDispatch::IntegrationTest
  test "an admin recolors the categories" do
    sign_in users(:family_admin)

    post category_palette_path

    assert_redirected_to categories_path
    assert_includes Family::CategoryPalette::COLORS, categories(:food_and_drink).reload.color
  end

  test "locked categories keep their colors" do
    sign_in user = users(:family_admin)
    user.family.update!(categories_locked: true)
    original = categories(:food_and_drink).color

    post category_palette_path

    assert_redirected_to categories_path
    assert_equal original, categories(:food_and_drink).reload.color
  end

  test "a member cannot recolor" do
    sign_in users(:family_member)
    original = categories(:food_and_drink).color

    post category_palette_path

    assert_equal original, categories(:food_and_drink).reload.color
  end

  test "the categories page offers the recolor action to admins" do
    sign_in users(:family_admin)

    get categories_path

    assert_response :ok
    assert_select "form[action=?]", category_palette_path
  end
end

# Recolors a family's categories in the ink-and-ember chart palette, so donut
# and Sankey segments, legends and category badges all match. The categories
# with the most transactions get the strongest colors; subcategories follow
# their parent (Category#propagate_color_to_subcategories).
class Family::CategoryPalette
  COLORS = %w[#F96B1F #1F1F23 #FFA266 #5C5C5C #B8430A #9E9E9E #FFC39C #363636].freeze

  attr_reader :family

  def initialize(family)
    @family = family
  end

  # @return [Integer] categories recolored
  def apply!
    Category.transaction do
      ranked_roots.each_with_index.count do |category, index|
        color = COLORS[index % COLORS.size]
        next false if category.color.casecmp?(color)

        category.update!(color: color)
      end
    end
  end

  private
    def ranked_roots
      roots = family.categories.where(parent_id: nil).to_a
      parent_of = family.categories.where.not(parent_id: nil).pluck(:id, :parent_id).to_h
      counts = Hash.new(0)
      Transaction.where(category_id: family.categories.select(:id)).group(:category_id).count.each do |category_id, count|
        counts[parent_of.fetch(category_id, category_id)] += count
      end

      roots.sort_by { |category| [ -counts[category.id], category.name.to_s.downcase ] }
    end
end

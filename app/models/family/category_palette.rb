# Recolors a family's categories in the chart palette, so donut
# and Sankey segments, legends and category badges all match. The categories
# with the most transactions get the strongest colors; subcategories follow
# their parent (Category#propagate_color_to_subcategories).
class Family::CategoryPalette
  # No red or pink: rings and bars turn red when a limit is exceeded.
  COLORS = %w[#007AFF #FF9500 #34C759 #AF52DE #30B0C7 #5AC8FA #FFCC00 #8E8E93].freeze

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

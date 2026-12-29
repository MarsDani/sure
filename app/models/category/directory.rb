# The family's category for a known purpose ("groceries", "tobacco"), whatever
# language or wording it goes by. One that doesn't exist yet is created, so a
# purchase that is recognized always has somewhere to go.
class Category::Directory
  Entry = Data.define(:color, :icon, :parent)

  ENTRIES = {
    "income" => [ "#22c55e", "circle-dollar-sign" ],
    "food_and_drink" => [ "#f97316", "utensils" ],
    "groceries" => [ "#f97316", "shopping-basket", "food_and_drink" ],
    "delivery" => [ "#f97316", "bike", "food_and_drink" ],
    "tobacco" => [ "#78716c", "flame" ],
    "shopping" => [ "#3b82f6", "shopping-cart" ],
    "transportation" => [ "#0ea5e9", "bus" ],
    "travel" => [ "#2563eb", "plane" ],
    "entertainment" => [ "#a855f7", "drama" ],
    "subscriptions" => [ "#6366f1", "wifi" ],
    "healthcare" => [ "#4da568", "pill" ],
    "personal_care" => [ "#14b8a6", "scissors" ],
    "sports_and_fitness" => [ "#10b981", "dumbbell" ],
    "home_improvement" => [ "#d97706", "hammer" ],
    "rent" => [ "#b45309", "home" ],
    "utilities" => [ "#eab308", "lightbulb" ],
    "insurance" => [ "#0284c7", "shield" ],
    "gifts_and_donations" => [ "#61c9ea", "hand-helping" ],
    "taxes" => [ "#dc2626", "landmark" ],
    "loan_payments" => [ "#e11d48", "credit-card" ],
    "services" => [ "#7c3aed", "briefcase" ],
    "fees" => [ "#6b7280", "receipt" ]
  }.transform_values { |color, icon, parent| Entry.new(color:, icon:, parent:) }.freeze

  # What else people call them.
  SYNONYMS = {
    "food_and_drink" => [ "еда", "питание", "кафе и рестораны", "рестораны", "кафе", "food", "eating out" ],
    "groceries" => [ "супермаркеты", "супермаркет", "продукты питания", "еда для дома", "supermarket" ],
    "delivery" => [ "доставка еды", "food delivery" ],
    "tobacco" => [ "сигареты", "cigarettes" ],
    "transportation" => [ "такси", "transport" ],
    "loan_payments" => [ "кредиты", "кредит", "кредиты и долги", "loans" ],
    "healthcare" => [ "здоровье", "медицина", "health" ],
    "rent" => [ "аренда жилья", "аренда квартиры", "ипотека / аренда", "mortgage / rent", "жильё", "жилье" ],
    "utilities" => [ "коммуналка", "жкх", "связь" ],
    "shopping" => [ "шопинг" ]
  }.freeze

  # Fewer than this and there is nothing for Claude to choose from.
  MIN_CATEGORIES = 5

  def initialize(family)
    @family = family
    @found = {}
  end

  # @param key [String, nil] one of ENTRIES
  # @return [Category, nil]
  def fetch(key)
    return unless ENTRIES.key?(key)

    @found[key] ||= find(key) || create(key)
  end

  # Gives a family that has hardly any categories the usual set.
  def complete!
    ENTRIES.each_key { |key| fetch(key) } if family.categories.count < MIN_CATEGORIES
  end

  private
    attr_reader :family

    def find(key)
      names(key).lazy.filter_map { |name| by_name[name] }.first
    end

    # The default's own name in every language first, then the synonyms.
    def names(key)
      LanguagesHelper::SUPPORTED_LOCALES.filter_map { |locale| name_in(locale, key)&.downcase }.uniq + SYNONYMS.fetch(key, [])
    end

    def name_in(locale, key)
      I18n.t("models.category.defaults.#{key}", locale: locale, default: [ :"models.category.known.#{key}", "" ], fallback: false).presence
    end

    def by_name
      @by_name ||= family.categories.index_by { |category| category.name.downcase }
    end

    def create(key)
      entry = ENTRIES.fetch(key)
      parent = fetch(entry.parent)
      # Categories are only two levels deep.
      parent = nil if parent&.parent_id

      family.categories.create!(
        name: name_in(locale, key) || name_in(I18n.default_locale, key),
        color: parent&.color || entry.color,
        lucide_icon: entry.icon,
        parent: parent
      ).tap { |category| by_name[category.name.downcase] = category }
    end

    # Runs in jobs too, where no request has set the language.
    def locale
      @locale ||= family.users.where.not(locale: [ nil, "" ]).order(:created_at).pick(:locale) || family.locale.presence || I18n.default_locale
    end
end

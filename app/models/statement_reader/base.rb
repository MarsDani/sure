# Shared by the readers of the banks. A subclass answers `recognized?` and
# `document`.
class StatementReader::Base
  # Merchant codes whose category is not a matter of taste.
  MCC_CATEGORIES = {
    "groceries" => [ 5411, 5422, 5441, 5451, 5462, 5499 ],
    "food_and_drink" => [ 5811, 5812, 5813, 5814 ],
    "transportation" => [ 3990, 4111, 4112, 4121, 4131, 4784, 5541, 5542, 5552, 7512, 7523 ],
    "travel" => [ 3000..3350, 3501..3838, 4411, 4511, 4722, 7011 ],
    "healthcare" => [ 5912, 8011, 8021, 8050, 8062, 8071, 8099 ],
    "personal_care" => [ 5977, 7230, 7298 ],
    "sports_and_fitness" => [ 5655, 5940, 5941, 7941, 7997 ],
    "entertainment" => [ 7832, 7841, 7922, 7929, 7991, 7996, 7999 ],
    "subscriptions" => [ 4899, 5815, 5816, 5817, 5818 ],
    "utilities" => [ 4814, 4900 ],
    "taxes" => [ 9311, 9222, 9390 ],
    "shopping" => [ 5300, 5310, 5311, 5331, 5399, 5611, 5621, 5631, 5641, 5651, 5661, 5691, 5699, 5732, 5942, 5945, 5992, 5999 ]
  }.freeze

  LATIN = {
    "а" => "a", "б" => "b", "в" => "v", "г" => "g", "д" => "d", "е" => "e", "ё" => "e", "ж" => "zh", "з" => "z",
    "и" => "i", "й" => "i", "к" => "k", "л" => "l", "м" => "m", "н" => "n", "о" => "o", "п" => "p", "р" => "r",
    "с" => "s", "т" => "t", "у" => "u", "ф" => "f", "х" => "kh", "ц" => "ts", "ч" => "ch", "ш" => "sh", "щ" => "shch",
    "ъ" => "ie", "ы" => "y", "ь" => "", "э" => "e", "ю" => "iu", "я" => "ia"
  }.freeze

  attr_reader :source

  def initialize(source)
    @source = source
  end

  def recognized?
    raise NotImplementedError
  end

  def document
    raise NotImplementedError
  end

  private
    def text
      source.text
    end

    # Pages end in form feeds, which would glue one page's last line to the
    # next page's first.
    def lines
      @lines ||= text.tr("\u00a0\u202f", "  ").split(/[\n\f]/).map(&:rstrip)
    end

    # "- 9 899.79", "6 848,12" and "-1.155,67" alike: the last separator is
    # the decimal one.
    def decimal(string)
      digits = string.to_s.gsub(/[^\d.,\-]/, "")
      whole, separator, fraction = digits.rpartition(/[.,]/)
      whole, fraction = digits, "" if separator.empty?
      BigDecimal("#{whole.gsub(/[.,]/, "")}.#{fraction.empty? ? "0" : fraction}")
    end

    def unreadable!(what)
      raise StatementReader::UnreadableError, "#{self.class.name.demodulize}: #{what}"
    end

    def squish(string)
      string.to_s.gsub(/[[:space:]]+/, " ").strip
    end

    # The spelling banks and passports use for a Russian name.
    def latin(string)
      string.to_s.downcase.gsub(/[а-яё]/) { |letter| LATIN.fetch(letter) }
    end

    def category_for_mcc(code)
      code = code.to_i
      return if code.zero?

      MCC_CATEGORIES.find { |_key, codes| codes.any? { |known| known === code } }&.first
    end
end

# Namespace for the three levels of the Charts page: Overview (where things
# are heading), Categories (what the money goes on) and CategoryDetail (one
# category down to its transactions).
module Analytics
  MONTH_OPTIONS = [ 3, 6, 12, 24 ].freeze
  DEFAULT_MONTHS = 12

  def self.months_param(value)
    months = value.to_i
    MONTH_OPTIONS.include?(months) ? months : DEFAULT_MONTHS
  end
end

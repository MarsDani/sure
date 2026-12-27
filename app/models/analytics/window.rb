# The last N calendar months, today's included, and the N months before them
# to compare with. The current month is unfinished, so averages and trends
# read the finished months only, unless there is no other.
class Analytics::Window
  attr_reader :months, :today

  def initialize(months:, today: Date.current)
    @months = months
    @today = today
  end

  def month_starts
    @month_starts ||= (months - 1).downto(0).map { |i| today.beginning_of_month - i.months }
  end

  def finished_month_starts
    @finished_month_starts ||= month_starts[0...-1].presence || month_starts
  end

  def period
    @period ||= Period.custom(start_date: month_starts.first, end_date: today)
  end

  def finished_period
    @finished_period ||= Period.custom(
      start_date: finished_month_starts.first,
      end_date: [ finished_month_starts.last.end_of_month, today ].min
    )
  end

  # As many months as finished_period, right before it.
  def previous_period
    @previous_period ||= Period.custom(
      start_date: finished_month_starts.first - finished_month_starts.size.months,
      end_date: finished_month_starts.first - 1.day
    )
  end

  def month_period(start)
    Period.custom(start_date: start, end_date: [ start.end_of_month, today ].min)
  end
end

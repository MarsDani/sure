class RecategorizeJob < ApplicationJob
  queue_as :medium_priority

  # One run at a time for a family, so that two don't create the same missing
  # category. The second waits instead of giving up: it may have been started
  # for operations the first didn't see yet.
  def perform(family)
    ActiveRecord::Base.with_connection do |connection|
      key = connection.quote("recategorize-#{family.id}")
      connection.execute("SELECT pg_advisory_lock(hashtextextended(#{key}, 0))")
      begin
        Family::Recategorizer.new(family).run
      ensure
        connection.execute("SELECT pg_advisory_unlock(hashtextextended(#{key}, 0))")
      end
    end
  end
end

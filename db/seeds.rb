# Loads the Demo (DemoLoader), the same made-up job search as "Try it with demo data", in the
# time zone of the Settings. Runs once: it does nothing when any Opportunity exists, so
# `bin/rails db:seed:replant` starts over.

# db:prepare also runs this file when it creates the database, which is how bin/setup makes a new
# tracker. That tracker must stay empty so first run opens the welcome (onboarding spec, section 3),
# so the Demo loads there only when a seeding task was asked for too.
seeding_tasks = %w[db:seed db:seed:replant db:setup db:reset]
top_level_tasks = defined?(Rake.application) ? Rake.application.top_level_tasks : []
if top_level_tasks.include?("db:prepare") && (top_level_tasks & seeding_tasks).empty?
  puts "Seeds skipped: a new tracker starts empty. Run bin/rails db:seed to load the demo."
  return
end

if Opportunity.exists?
  puts "Seeds skipped: Opportunities already exist."
  return
end

DemoLoader.call(time_zone: Setting.current.time_zone)

puts "Loaded the demo: #{Opportunity.count} Opportunities: " +
  Opportunity.group(:stage).count.map { |stage, count| "#{count} #{stage}" }.join(", ")

# Loads the Demo (DemoLoader), the same made-up job search as "Try it with demo data", in the
# time zone of the Settings. Runs once: it does nothing when any Opportunity exists, so
# `bin/rails db:seed:replant` starts over.

if Opportunity.exists?
  puts "Seeds skipped: Opportunities already exist."
  return
end

DemoLoader.call(time_zone: Setting.current.time_zone)

puts "Loaded the demo: #{Opportunity.count} Opportunities: " +
  Opportunity.group(:stage).count.map { |stage, count| "#{count} #{stage}" }.join(", ")

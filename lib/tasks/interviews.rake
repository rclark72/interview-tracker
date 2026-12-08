namespace :interviews do
  desc "Fold together duplicate Interviews that earlier hand merges left behind"
  task collapse_duplicates: :environment do
    Opportunity.unmerged.find_each do |opportunity|
      folded = InterviewDuplicates.collapse!(opportunity)
      next if folded.empty?

      puts "#{opportunity.display_name}: folded #{folded.size} duplicate Interview(s) (#{folded.map(&:id).join(', ')})"
    end
  end
end

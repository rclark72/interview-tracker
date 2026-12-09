# One place for the owner's notes: an Opportunity's Prep notes become its Notes, and each
# Company's notes move onto every Opportunity at that Company, after whatever Notes it already has.
class FoldCompanyNotesIntoOpportunityNotes < ActiveRecord::Migration[8.1]
  class Company < ActiveRecord::Base
    self.table_name = "companies"
  end

  class Opportunity < ActiveRecord::Base
    self.table_name = "opportunities"
  end

  class AutomaticMerge < ActiveRecord::Base
    self.table_name = "automatic_merges"
  end

  def up
    rename_column :opportunities, :prep_notes, :notes
    Opportunity.reset_column_information

    Company.where.not(notes: [ nil, "" ]).find_each do |company|
      Opportunity.where(company_id: company.id).find_each do |opportunity|
        notes = [ opportunity.notes, company.notes ].compact_blank.uniq.join("\n\n")
        opportunity.update_columns(notes:)
      end
    end
    remove_column :companies, :notes

    # An Automatic merge's journal names the columns it changed, so its undo can put them back.
    AutomaticMerge.find_each do |merge|
      fields = merge.journal["fields"]
      next unless fields&.any? { _1.first == "prep_notes" }

      journal = merge.journal.merge("fields" => fields.map { |column, *rest| [ column == "prep_notes" ? "notes" : column, *rest ] })
      merge.update_columns(journal:)
    end
  end

  def down
    add_column :companies, :notes, :text
    rename_column :opportunities, :notes, :prep_notes
    AutomaticMerge.reset_column_information
    AutomaticMerge.find_each do |merge|
      fields = merge.journal["fields"]
      next unless fields&.any? { _1.first == "notes" }

      journal = merge.journal.merge("fields" => fields.map { |column, *rest| [ column == "notes" ? "prep_notes" : column, *rest ] })
      merge.update_columns(journal:)
    end
  end
end

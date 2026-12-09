# The Apify key and the LLM key share one name for a key with no credit left: no_credits (KeyStatus).
# The Apify key's status and every LinkedIn lookup or search waiting for it said no_credit.
class RenameApifyNoCreditToNoCredits < ActiveRecord::Migration[8.1]
  COLUMNS = { settings: :apify_key_failure, contact_profiles: :failure_reason, owner_profiles: :failure_reason,
              linkedin_searches: :failure_reason }.freeze

  def up = rename("no_credit", "no_credits")
  def down = rename("no_credits", "no_credit")

  private

  def rename(from, to)
    COLUMNS.each do |table, column|
      execute "UPDATE #{table} SET #{column} = #{quote(to)} WHERE #{column} = #{quote(from)}"
    end
  end

  def quote(value) = connection.quote(value)
end

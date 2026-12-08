# A lookup that failed because of the LLM key (wrong_key or no_credits) says so, so it can be
# tried again once the key is fixed. "Nothing reliable was found" is not a failure of the key.
class CompanyProfileKeyFailure < ActiveRecord::Migration[8.1]
  def change
    add_column :company_profiles, :key_failure, :string
  end
end

# A call that failed because of the LLM key (wrong_key or no_credits) says so. Such a failure is
# the key's fault, not the Email's, so it doesn't count toward giving up on the Email
# (EmailProcessing::MAX_FAILURES): the Email waits until the key is fixed.
class ExtractionKeyFailure < ActiveRecord::Migration[8.1]
  def change
    add_column :extractions, :key_failure, :string
  end
end

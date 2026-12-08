class AddPreparedTextToEmails < ActiveRecord::Migration[8.1]
  def change
    change_table :emails do |t|
      # What the LLM is given for this Email (EmailPreparer), and which version of the rules made it.
      t.text :prepared_text
      t.integer :preparer_version
      # True when the body passed the length limit and its end was left out.
      t.boolean :prepared_text_cut, null: false, default: false
    end
  end
end

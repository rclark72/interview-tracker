# Companies and Agencies are looked up by their name's key: case, punctuation and trailing legal
# suffixes aside (OrganizationName, ADR 0004). Existing ones get theirs here. Duplicates already
# made keep their own records; merging those is a separate one-time pass.
class AddNameKeyToCompaniesAndAgencies < ActiveRecord::Migration[8.1]
  class Company < ActiveRecord::Base
    self.table_name = "companies"
  end

  class Agency < ActiveRecord::Base
    self.table_name = "agencies"
  end

  def up
    [ Company, Agency ].each do |klass|
      add_column klass.table_name, :name_key, :string
      klass.reset_column_information
      klass.find_each { |record| record.update_columns(name_key: OrganizationName.key(record.name)) }
      change_column_null klass.table_name, :name_key, false
      add_index klass.table_name, :name_key
    end
  end

  def down
    remove_column :companies, :name_key
    remove_column :agencies, :name_key
  end
end

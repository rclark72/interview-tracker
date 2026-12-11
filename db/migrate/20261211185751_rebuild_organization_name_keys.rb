# The name rule now reads dotted suffixes ("L.L.C.", "S.A.") and a lone "&" (OrganizationName), so
# keys stored by the earlier migration are brought in line with it.
class RebuildOrganizationNameKeys < ActiveRecord::Migration[8.1]
  def up
    OrganizationName.rebuild_keys!
  end

  def down
  end
end

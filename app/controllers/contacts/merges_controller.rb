# A hand merge of two Contacts, from the People list on an Opportunity page.
class Contacts::MergesController < MergesController
  private

  def merge_scope
    Contact.includes(:addresses, :employer)
  end
end

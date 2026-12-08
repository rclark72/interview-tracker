# The Inbox fields the owner may send, in Settings and on the setup checklist alike. Only Other
# IMAP server has its own server settings, and the provider is chosen only when an Inbox is added.
module InboxParams
  extend ActiveSupport::Concern

  private

  def new_inbox_params
    params.fetch(:inbox, {}).permit(:provider, *Inbox::SERVER_FIELDS, :address, :app_password).compact_blank
  end

  # A blank password keeps the saved one, and a blank address the saved address; a blank login or
  # Sent folder goes back to the default.
  def inbox_params(inbox)
    fields = inbox.other? ? [ *Inbox::SERVER_FIELDS, :address, :app_password ] : %i[address app_password]
    permitted = params.fetch(:inbox, {}).permit(*fields)
    permitted.delete(:app_password) if permitted[:app_password].blank?
    permitted.delete(:address) if permitted[:address].blank?
    permitted
  end
end

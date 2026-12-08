# One sender's Filtered emails, for the owner to skim: senders with the most come first.
FilteredSender = Data.define(:address, :name, :emails) do
  def self.all
    Email.filtered.includes(:inbox).order(sent_at: :desc).group_by(&:from_address)
         .map { |address, emails| new(address:, name: emails.filter_map(&:from_name).first, emails:) }
         .sort_by { [ -_1.emails.size, _1.address ] }
  end
end

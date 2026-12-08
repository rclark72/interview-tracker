# Brandfetch's Logo API: Company logos are hotlinked from its CDN with the owner's client ID.
module Brandfetch
  def self.logo_url(domain, client_id)
    "https://cdn.brandfetch.io/domain/#{ERB::Util.url_encode(domain)}?c=#{ERB::Util.url_encode(client_id)}"
  end
end

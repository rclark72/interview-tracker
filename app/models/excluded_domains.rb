# Domains that never identify a Company or an Agency: applicant tracking and scheduling hosts,
# and personal mail providers. Read from the list files in config/lists.
module ExcludedDomains
  LIST_FILES = {
    ats: Rails.root.join("config/lists/ats_hosts.txt"),
    personal: Rails.root.join("config/lists/personal_mail_domains.txt")
  }.freeze

  module_function

  # :ats, :personal, or nil when the domain is not excluded.
  def reason_for(domain)
    domain = normalize(domain)
    lists.each do |reason, entries|
      return reason if entries.any? { |entry| domain == entry || domain.end_with?(".#{entry}") }
    end
    nil
  end

  def excluded?(domain)
    !reason_for(domain).nil?
  end

  def normalize(domain)
    domain.to_s.strip.downcase.delete_prefix("@").delete_suffix(".")
  end

  def lists
    @lists ||= LIST_FILES.transform_values { |path| read(path) }
  end

  def read(path)
    File.readlines(path, chomp: true).map { |line| normalize(line.sub(/#.*/, "")) }.reject(&:empty?)
  end
end

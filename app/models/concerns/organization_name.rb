# How a Company's or Agency's name is matched: once case, punctuation and trailing legal suffixes
# ("Inc", "LLC", "Ltd", "GmbH" and the like) are ignored, so "Acme", "Acme, Inc." and "ACME Inc"
# are one name and the tracker avoids making the duplicate at all (ADR 0004). Every lookup by name
# goes through here; the key is stored in name_key so a lookup is one indexed query.
module OrganizationName
  extend ActiveSupport::Concern

  LEGAL_SUFFIXES = %w[
    inc incorporated corp corporation co llc llp lp ltd limited plc gmbh ag kg sa sas sarl srl spa
    bv nv ab as oy pty pte pvt
  ].freeze

  # The name as it is matched: lower-case words with the punctuation between them gone and any
  # trailing legal suffixes dropped, keeping at least one word. Nil for a blank name.
  def self.key(name)
    words = name.to_s.unicode_normalize(:nfkc).downcase.scan(/[[:alnum:]&]+/)
    words.pop while words.size > 1 && LEGAL_SUFFIXES.include?(words.last)
    words.join(" ").presence
  end

  included do
    before_validation { self.name_key = OrganizationName.key(name) }
  end

  class_methods do
    # The one with this name, by the rule above; the oldest if duplicates from before it exist.
    def named(name)
      key = OrganizationName.key(name)
      where(name_key: key).order(:id).first if key
    end
  end

  # Whether this is the one called that, by the rule above.
  def named?(name)
    key = OrganizationName.key(name)
    !key.nil? && key == OrganizationName.key(self.name)
  end

  # Whether text names it as whole words, its key's words apart from case, punctuation and legal
  # suffixes ("ACME Inc." and "acme" both name "Acme, Inc.").
  def named_in?(text)
    words = OrganizationName.key(name).to_s.split
    return false if words.empty?

    text.to_s.match?(/(?<![[:alnum:]])#{words.map { Regexp.escape(_1) }.join('[^[:alnum:]]+')}(?![[:alnum:]])/i)
  end
end

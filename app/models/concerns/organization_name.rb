# How a Company's or Agency's name is matched: once case, punctuation and trailing legal suffixes
# ("Inc", "LLC", "L.L.C.", "Ltd", "GmbH" and the like) are ignored, so "Acme", "Acme, Inc." and
# "ACME Inc" are one name and the tracker avoids making the duplicate at all (ADR 0004). A lone "&"
# reads as "and", and one left at the end by a dropped suffix goes too ("Morgan Stanley & Co." is
# "Morgan Stanley"). "Company" is not a legal suffix: "Bain & Company" and "Bain" stay apart, as
# they may well be different firms. Every lookup by name goes through here; the key is stored in
# name_key so a lookup is one indexed query (rebuild_keys! when the rule changes).
module OrganizationName
  extend ActiveSupport::Concern

  LEGAL_SUFFIXES = %w[
    inc incorporated corp corporation co llc llp lp ltd limited plc gmbh ag kg sa sas sarl srl spa
    bv nv ab as oy pty pte pvt
  ].freeze

  # The name as it is matched: its words (below) with any trailing legal suffixes dropped, never
  # leaving nothing or a lone "The" ("The Limited" stays "the limited"). A name with no letters or
  # digits ("—") is matched as written, case and spacing aside. Nil for a blank name.
  def self.key(name)
    words = words(name)
    while LEGAL_SUFFIXES.include?(words.last) && name_left_without_last?(words)
      words.pop
      words.pop if words.last == "and" && name_left_without_last?(words) # "Morgan Stanley & Co."
    end
    words.join(" ").presence || name.to_s.unicode_normalize(:nfkc).squish.downcase.presence
  end

  # Letters set apart by dots ("L.L.C.", "S.A.", "N.V.") are one word.
  DOTTED = /(?<![[:alnum:]])[[:alnum:]](?:\.[[:alnum:]])+\.?(?![[:alnum:]])/

  # The lower-case words of a name or text, with the punctuation between them gone.
  def self.words(text)
    text.to_s.unicode_normalize(:nfkc).downcase.gsub(DOTTED) { _1.delete(".") }.scan(/[[:alnum:]&]+/)
      .map { _1 == "&" ? "and" : _1 }
  end

  # Recomputes every stored key. The key is kept in name_key, so a change to the rule above leaves
  # the stored ones stale until this runs: a change to the rule comes with a migration that calls
  # it. Writes that skip callbacks (insert_all, update_columns) must set name_key themselves.
  def self.rebuild_keys!
    [ Company, Agency ].each do |klass|
      klass.select(:id, :name, :name_key).find_each do |record|
        key = key(record.name)
        record.update_columns(name_key: key) unless record.name_key == key
      end
    end
  end

  # Whether the words still name something once the last is dropped: more than a lone "The", so
  # "The Limited" stays itself.
  def self.name_left_without_last?(words) = (words[0...-1] - [ "the" ]).any?
  private_class_method :name_left_without_last?

  included do
    before_validation { self.name_key = OrganizationName.key(name) }

    # A new name may be close to another of its kind's (LikelyDuplicates). Every save up to the
    # commit counts, not only the last: saved_change_to_name_key? alone, read on commit, would miss
    # a rename followed by another save in the same transaction.
    after_save { @name_key_changed_before_commit = true if saved_change_to_name_key? }
    after_rollback { @name_key_changed_before_commit = false }
    after_commit :suggest_close_names, on: %i[create update]
  end

  class_methods do
    # The one with this name, by the rule above; the oldest if duplicates from before it exist.
    def named(name)
      key = OrganizationName.key(name)
      where(name_key: key).order(:id).first if key
    end
  end

  # The owner corrects the name. Another of its kind already called that, by the rule above, is
  # the same one, so this one is merged into it on its own, with a Flag
  # (docs/adr/0004-every-merge-automatic-and-undoable.md, AutomaticMerge.merge!). That one keeps
  # its name, and the name as typed, when it reads otherwise, becomes a Suggested change on it. Its
  # own name with another suffix is a plain rename. Returns the Merge, or nil for a plain rename.
  def rename_by_hand!(name)
    name = name.to_s.squish
    namesake = self.class.named(name)
    return AutomaticMerge.merge!(namesake, self, reason: :renamed, renamed_to: name) if namesake && namesake != self

    update!(name:)
    nil
  end

  # Whether this is the one called that, by the rule above. Its own key is worked out from its
  # name rather than read from name_key, so an unsaved or just-renamed one answers too.
  def named?(name)
    key = OrganizationName.key(name)
    !key.nil? && key == OrganizationName.key(self.name)
  end

  # Whether text names it: its key's words appear one after another among the text's words
  # ("ACME Inc." and "acme" both name "Acme, Inc."). A name of only punctuation is never named.
  def named_in?(text)
    name_words = OrganizationName.words(OrganizationName.key(name))
    return false if name_words.empty?

    OrganizationName.words(text).each_cons(name_words.size).include?(name_words)
  end

  private

  def suggest_close_names
    return unless @name_key_changed_before_commit

    @name_key_changed_before_commit = false
    LikelyDuplicates.suggest_close_names(self)
  end
end

# Whether two Role titles look like the same opening, for Merge suggestions. Titles are compared
# as sets of words, lowercased, with punctuation and filler dropped and common abbreviations
# spelled out. They are similar when the words are the same, when one title's words are all in
# the other ("Software Engineer" and "Senior Software Engineer"), or when at least three quarters
# of their words are shared. An Automatic merge needs the same title (see same?). Two openings an Email names separately ("Senior Engineer, Payments"
# and "Senior Engineer, Search") share too few to count.
module RoleTitle
  FILLER = %w[a an the of and for in at to].freeze

  ABBREVIATIONS = {
    "sr" => "senior", "jr" => "junior", "eng" => "engineer", "engr" => "engineer",
    "swe" => %w[software engineer], "sde" => %w[software engineer], "mgr" => "manager",
    "dev" => "developer", "mts" => %w[member technical staff], "em" => %w[engineering manager],
    "pm" => %w[product manager], "ml" => %w[machine learning], "ai" => %w[artificial intelligence]
  }.freeze

  SIMILARITY = 0.75

  module_function

  def similar?(first, second)
    a, b = words(first), words(second)
    return false if a.empty? || b.empty?

    a.subset?(b) || b.subset?(a) || (a & b).size.fdiv((a | b).size) >= SIMILARITY
  end

  # The same title once case, punctuation, filler and abbreviations are set aside: "Sr. SWE" and
  # "Senior Software Engineer". What an Automatic merge needs; similar? only suggests.
  def same?(first, second)
    a = words(first)
    a.any? && a == words(second)
  end

  def words(title)
    title.to_s.downcase.scan(/[a-z0-9+#]+/)
         .flat_map { |word| Array(ABBREVIATIONS.fetch(word, word)) }
         .reject { |word| FILLER.include?(word) }
         .to_set
  end
end

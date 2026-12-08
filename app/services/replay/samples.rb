require "csv"
require Rails.root.join("tools/sample_fetcher/lib/sample_fetcher/samples_dir").to_s

module Replay
  # The owner's labelled samples, as the sample fetcher writes them: labels.csv and one .eml per
  # row, in date order, with the owner's addresses, which mark their own sent mail. A row's thread
  # is its inbox's thread id from labels.csv, or else the thread root in the message's own headers.
  # SyntheticSamples is the committed set of made-up Emails in the same shape.
  class Samples
    include Enumerable

    # company, role and stage are the owner's labels for the Opportunity an interview Email is about;
    # labelled_thread is the thread column, blank when the owner gave none.
    Sample = Data.define(:file, :inbox, :label, :thread_key, :source, :headers, :company, :role, :stage,
                         :labelled_thread) do
      def interview? = label == "interview"
      def lookalike? = label == "lookalike"
      def sent_at = headers.date
      def from_address = ContactAddress.normalize(headers.from[:address])
      def subject = headers.subject

      # What the Prefilter reads from the message beyond the Email's own fields.
      def known_content
        Prefilter::KnownContent.new(calendar_invite: Prefilter.calendar_part?(Mail.new(source)),
                                    text: Prefilter.text_of(source))
      end
    end

    # SAMPLES_DIR, refused when it sits inside a git repository, the sample fetcher's check.
    def self.dir(env = ENV)
      dir = SampleFetcher::SamplesDir.resolve(env)
      raise Error, "#{dir} does not exist. Set SAMPLES_DIR to the sample fetcher's folder." unless File.directory?(dir)

      dir
    end

    # owner_addresses: normalized, as ContactAddress compares them.
    attr_reader :dir, :owner_addresses

    def initialize(dir, owner_addresses:)
      @dir = dir
      @owner_addresses = owner_addresses.map { ContactAddress.normalize(_1) }.uniq
    end

    def synthetic? = false

    # The folder as a report shows it: relative to the repository when inside it, so a report of
    # the committed synthetic Emails reads the same in every checkout.
    def shown_dir
      path = Pathname(dir).expand_path
      path.ascend.include?(Rails.root) ? path.relative_path_from(Rails.root).to_s : dir
    end

    def each(&)
      samples.each(&)
    end

    private

    def samples
      @samples ||= rows.map { |row| sample(row) }
                       .sort_by { |s| [ s.sent_at ? 0 : 1, s.sent_at || DateTime.new, s.file ] }
    end

    def rows
      path = File.join(dir, "labels.csv")
      raise Error, "No labels.csv in #{dir}. Run the sample fetcher's fetch first." unless File.exist?(path)

      CSV.read(path, headers: true).reject { _1["file"].to_s.strip.empty? }
    end

    def sample(row)
      path = File.join(dir, row["file"])
      raise Error, "labels.csv lists #{row['file']}, which is not in #{dir}." unless File.exist?(path)

      source = File.binread(path).force_encoding(Encoding::UTF_8).scrub
      headers = EmailHeaders.new(source)
      Sample.new(file: shown_file(row["file"]), inbox: row["inbox"].to_s, label: row["label"].to_s.strip.downcase,
                 thread_key: row["thread"].to_s.strip.presence || headers.thread_root || row["file"],
                 source:, headers:, company: label(row, "company"), role: label(row, "role"),
                 stage: label(row, "stage"), labelled_thread: label(row, "thread"))
    end

    # The name a sample is shown and saved under.
    def shown_file(file) = file

    def label(row, column)
      row[column].to_s.strip.presence
    end
  end
end

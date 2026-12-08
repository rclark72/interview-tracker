require "csv"
require Rails.root.join("tools/sample_fetcher/lib/sample_fetcher/samples_dir").to_s

module Replay
  # The labelled sample set the sample fetcher writes: labels.csv and one .eml per row, in date
  # order. A row's thread is its inbox's thread id from labels.csv, or else the thread root in the
  # message's own headers.
  #
  # The synthetic set is a folder of the same shape committed in the repository: made-up Emails to
  # a made-up owner, replayed and scored apart from the owner's samples (spec section 13). Its file
  # names are shown with a synthetic/ prefix.
  class Samples
    include Enumerable

    # company, role and stage are the owner's labels for the Opportunity an interview Email is about;
    # labelled_thread is the thread column, blank when the owner gave none.
    Sample = Data.define(:file, :inbox, :label, :thread_key, :source, :headers, :company, :role, :stage,
                         :labelled_thread, :synthetic) do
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

    SYNTHETIC_DIR = Rails.root.join("replay/synthetic").to_s
    # The made-up owner the synthetic Emails are written to. Fixed, so their prepared text, and
    # with it the reuse of saved answers, doesn't depend on whose checkout replays them.
    SYNTHETIC_OWNER = "alex@candidate.example".freeze

    def self.synthetic(dir = SYNTHETIC_DIR) = new(dir, synthetic: true)

    attr_reader :dir

    def initialize(dir, synthetic: false)
      @dir = dir
      @synthetic = synthetic
    end

    def synthetic? = @synthetic

    # The owner's addresses for the synthetic set; nil for the owner's own samples, whose
    # addresses replay is given.
    def owner_addresses = (synthetic? ? [ SYNTHETIC_OWNER ] : nil)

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
      file = synthetic? ? "synthetic/#{row['file']}" : row["file"]
      Sample.new(file:, inbox: row["inbox"].to_s, label: row["label"].to_s.strip.downcase,
                 thread_key: row["thread"].to_s.strip.presence || headers.thread_root || row["file"],
                 source:, headers:, company: label(row, "company"), role: label(row, "role"),
                 stage: label(row, "stage"), labelled_thread: label(row, "thread"), synthetic: synthetic?)
    end

    def label(row, column)
      row[column].to_s.strip.presence
    end
  end
end

# frozen_string_literal: true

require "csv"
require "fileutils"
require "date"
require_relative "sample_fetcher/read_only_mailbox"
require_relative "sample_fetcher/accounts"
require_relative "sample_fetcher/header"
require_relative "sample_fetcher/guess"

# Collects a labelled sample set of real emails for the interview tracker.
#
#   list  -> writes candidates.csv: likely interview mail and lookalikes
#   fetch -> downloads every row marked pick=y as .eml and adds it to labels.csv
#
# Everything is read-only on the server and written only to SAMPLES_DIR,
# which must sit outside any git repository.
module SampleFetcher
  class Error < StandardError; end

  CANDIDATE_COLUMNS = %w[pick inbox mailbox uidvalidity uid thread date from subject guess].freeze
  LABEL_COLUMNS = %w[file inbox label kind company role stage thread note].freeze

  module_function

  def samples_dir(env = ENV)
    dir = File.expand_path(env.fetch("SAMPLES_DIR", "~/interview-tracker-samples"))
    if (repo = enclosing_git_repo(dir))
      raise Error, "#{dir} is inside the git repository #{repo}. Pick a folder outside any repo so emails are never committed."
    end

    FileUtils.mkdir_p(dir)
    dir
  end

  def enclosing_git_repo(dir)
    path = dir
    loop do
      return path if File.exist?(File.join(path, ".git"))

      parent = File.dirname(path)
      return nil if parent == path

      path = parent
    end
  end

  # connect: ->(account) { yields a Net::IMAP-like object, logged in }
  def list(accounts:, dir:, days: 60, today: Date.today, force: false, connect: method(:connect), out: $stdout)
    path = File.join(dir, "candidates.csv")
    raise Error, "#{path} exists. Pass --force to overwrite it (your picks in it will be lost)." if File.exist?(path) && !force

    since = today - days
    rows = []
    accounts.each do |account|
      connect.call(account) do |imap|
        account.mailboxes.each do |mailbox|
          box = ReadOnlyMailbox.new(imap, thread_attr: account.thread_attr).open(mailbox)
          uids = box.uids_since(since)
          out.puts "#{account.name} #{mailbox}: #{uids.size} messages since #{since}"
          box.each_header(uids) do |msg|
            h = Header.parse(msg[:header])
            kind = Guess.kind(from: h["from"], subject: h["subject"])
            next unless kind

            rows << ["", account.name, mailbox, box.uidvalidity, msg[:uid], msg[:thread],
                     h["date"], h["from"], h["subject"], kind]
          end
        end
      end
    end

    rows.sort_by! { |r| [r[1], r[9], r[5].to_s, r[4]] }
    write_csv(path, CANDIDATE_COLUMNS, rows)
    out.puts "Wrote #{rows.size} candidates to #{path}"
    rows.size
  end

  def fetch(accounts:, dir:, connect: method(:connect), out: $stdout)
    cand_path = File.join(dir, "candidates.csv")
    raise Error, "No #{cand_path}. Run `list` first." unless File.exist?(cand_path)

    picks = CSV.read(cand_path, headers: true).select { |r| r["pick"].to_s.strip.match?(/\A(y|yes|x|1)\z/i) }
    labels_path = File.join(dir, "labels.csv")
    labelled = File.exist?(labels_path) ? CSV.read(labels_path, headers: true).map { |r| r["file"] } : []
    new_labels = []

    picks.group_by { |r| r["inbox"] }.each do |inbox, rows|
      account = accounts.find { |a| a.name == inbox }
      raise Error, "Rows for #{inbox} are picked but its address or app password is not set." unless account

      FileUtils.mkdir_p(File.join(dir, inbox))
      connect.call(account) do |imap|
        rows.group_by { |r| r["mailbox"] }.each do |mailbox, mrows|
          box = ReadOnlyMailbox.new(imap, thread_attr: account.thread_attr).open(mailbox)
          mrows.each do |r|
            if r["uidvalidity"].to_s != box.uidvalidity.to_s
              raise Error, "#{inbox} #{mailbox} changed since `list` (UIDVALIDITY). Run `list --force` again."
            end

            file = "#{inbox}/#{account.prefix}-#{r['uid']}.eml"
            full = File.join(dir, file)
            unless File.exist?(full)
              raw = box.raw(Integer(r["uid"]))
              raise Error, "#{inbox} #{mailbox} uid #{r['uid']} not found" unless raw

              File.binwrite(full, raw)
              out.puts "saved #{file}"
            end
            next if labelled.include?(file)

            new_labels << [file, inbox, Guess.label(r["guess"]), r["guess"], "", "", "", r["thread"], r["subject"]]
          end
        end
      end
    end

    append_csv(labels_path, LABEL_COLUMNS, new_labels)
    out.puts "#{picks.size} picked, #{new_labels.size} added to #{labels_path}"
    new_labels.size
  end

  def connect(account)
    imap = Net::IMAP.new(account.host, port: 993, ssl: true)
    imap.login(account.user, account.password)
    yield imap
  ensure
    begin
      imap&.logout
    rescue StandardError
      nil
    end
    imap&.disconnect
  end

  def write_csv(path, columns, rows)
    CSV.open(path, "w") do |csv|
      csv << columns
      rows.each { |r| csv << r }
    end
  end

  def append_csv(path, columns, rows)
    new_file = !File.exist?(path)
    CSV.open(path, "a") do |csv|
      csv << columns if new_file
      rows.each { |r| csv << r }
    end
  end
end

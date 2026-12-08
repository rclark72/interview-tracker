# frozen_string_literal: true

module SampleFetcher
  Account = Struct.new(:name, :prefix, :host, :user, :password, :mailboxes, :thread_attr, keyword_init: true)

  # Reads accounts from the environment. An account with no address or
  # app password set is skipped, so either inbox can be used alone.
  module Accounts
    module_function

    def from_env(env = ENV)
      [
        build(env, name: "gmail", prefix: "g", host: "imap.gmail.com",
                   user: "GMAIL_ADDRESS", password: "GMAIL_APP_PASSWORD",
                   mailboxes: env.fetch("GMAIL_MAILBOXES", "[Gmail]/All Mail"),
                   thread_attr: "X-GM-THRID"),
        build(env, name: "fastmail", prefix: "f", host: "imap.fastmail.com",
                   user: "FASTMAIL_ADDRESS", password: "FASTMAIL_APP_PASSWORD",
                   mailboxes: env.fetch("FASTMAIL_MAILBOXES", "INBOX"),
                   thread_attr: "THREADID")
      ].compact
    end

    def build(env, name:, prefix:, host:, user:, password:, mailboxes:, thread_attr:)
      u = env[user].to_s.strip
      p = env[password].to_s.delete(" ")
      return nil if u.empty? || p.empty?

      Account.new(name:, prefix:, host:, user: u, password: p,
                  mailboxes: mailboxes.split(",").map(&:strip).reject(&:empty?),
                  thread_attr:)
    end
  end
end

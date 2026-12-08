module Replay
  # An empty database for one full replay: a new SQLite file in a temporary folder, loaded from
  # db/schema.rb and connected in place of the checkout's own for the length of the block. The
  # checkout's database is never written, and the file is deleted afterwards.
  module ThrowawayDatabase
    module_function

    def use
      original = ActiveRecord::Base.connection_db_config
      Dir.mktmpdir("replay-db") do |dir|
        ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: File.join(dir, "replay.sqlite3"))
        ActiveRecord::Schema.verbose = false
        load Rails.root.join("db/schema.rb").to_s
        yield
      ensure
        ActiveRecord::Base.establish_connection(original)
      end
    end
  end
end

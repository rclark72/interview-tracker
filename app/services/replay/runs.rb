module Replay
  # The runs saved in the samples folder, under replay-runs/: one JSON file per run (RunRecord)
  # with its Markdown report beside it. Saved answers are reused by later runs (see Answers).
  class Runs
    FOLDER = "replay-runs".freeze

    def initialize(samples_dir)
      @dir = File.join(samples_dir, FOLDER)
    end

    # Oldest first.
    def all
      @all ||= Dir[File.join(@dir, "*.json")].filter_map { read(_1) }.sort_by { [ _1.started_at.to_s, _1.id.to_s ] }
    end

    def latest = all.last

    # By id, or else the latest run whose id starts with name.
    def find(name)
      all.find { _1.id == name } || all.reverse.find { _1.id.start_with?(name) } ||
        raise(Error, "No saved run named #{name} in #{@dir}.")
    end

    # Every answer a saved run got from the LLM, by what it answered.
    def answers
      all.flat_map(&:answers).select(&:reusable?).index_by(&:key)
    end

    # A run id: when it started and with which model, unique in the folder.
    def new_id(started_at, model)
      base = "#{started_at.utc.strftime('%Y%m%d-%H%M%S')}-#{model}"
      id = base
      n = 1
      id = "#{base}-#{n += 1}" while File.exist?(File.join(@dir, "#{id}.json"))
      id
    end

    def save(run, report)
      FileUtils.mkdir_p(@dir)
      File.write(File.join(@dir, "#{run.id}.json"), JSON.pretty_generate(run.as_json))
      File.write(File.join(@dir, "#{run.id}.md"), report)
      @all = nil
    end

    private

    def read(path)
      RunRecord.from_json(JSON.parse(File.read(path)))
    rescue JSON::ParserError
      nil
    end
  end
end

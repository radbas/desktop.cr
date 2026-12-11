require "log"

module Radbas::Desktop
  # :nodoc:
  module AppLog
    MAX_SIZE = 1_000_000

    # Logs to `<dir>/app.log` (the previous run's log is kept as `app.log.1`
    # once it gets too big) and to stderr where there is one. Returns the log
    # file, nil if it can't be opened.
    #
    # Sync dispatch: the default async one writes from a fiber of the main
    # thread, which `view.run` blocks.
    def self.setup(dir : Path, debug : Bool) : Path?
      level = debug ? Log::Severity::Debug : Log::Severity::Info
      path = dir / "app.log"
      file = begin
        open(path)
      rescue ex : IO::Error
        STDERR.puts "can't open #{path}: #{ex.message}" rescue nil
        nil
      end

      Log.setup do |config|
        config.bind "*", level, Log::IOBackend.new(file, dispatcher: :sync) if file
        # GUI apps on Windows have no usable stderr
        config.bind "*", level, Log::IOBackend.new(STDERR, dispatcher: :sync) if debug || !{{ flag?(:windows) }}
      end

      file && path
    end

    private def self.open(path : Path) : File
      Dir.mkdir_p(path.parent)
      if (info = File.info?(path)) && info.size > MAX_SIZE
        File.rename(path, "#{path}.1")
      end
      File.open(path, "a")
    end
  end
end

require "yaml"

module Bonchi
  class Config
    include Colors

    KNOWN_KEYS = %w[min_version copy link ports replace edit pre_setup setup].freeze

    attr_reader :copy, :link, :ports, :replace, :pre_setup, :setup

    def initialize(path)
      # A file with every key commented out (as `bonchi init` generates) loads as nil.
      data = YAML.load_file(path) || {}

      unknown = data.keys - KNOWN_KEYS
      unknown.each { |k| warn "#{color(:yellow)}Warning:#{reset} unknown key '#{k}' in .worktree.yml, ignoring" }

      check_min_version!(data["min_version"]) if data["min_version"]

      if data.key?("replace") && data.key?("edit")
        abort "#{color(:red)}Error:#{reset} both 'edit' and 'replace' set in .worktree.yml — use 'edit' (preferred)"
      end

      @copy = Array(data["copy"])
      @link = Array(data["link"])
      @ports = Array(data["ports"])
      @replace = data["edit"] || data["replace"] || {}
      @pre_setup = Array(data["pre_setup"])
      @setup = data["setup"]

      validate!
    end

    def self.from_main_worktree
      from_worktree(Git.main_worktree)
    end

    # Whether setup has a config to run with for the worktree at dir: its
    # own .worktree.yml, or the main worktree's.
    def self.exist_for?(dir)
      [dir, Git.main_worktree].any? { |d| File.exist?(File.join(d, ".worktree.yml")) }
    end

    def self.from_worktree(dir)
      path = File.join(dir, ".worktree.yml")
      return nil unless File.exist?(path)

      new(path)
    end

    private

    def check_min_version!(min_version)
      required = Gem::Version.new(min_version.to_s)
      current = Gem::Version.new(VERSION)
      return if current >= required

      abort "#{color(:red)}Error:#{reset} .worktree.yml requires bonchi >= #{required}, but you have #{current}. Run `gem install bonchi` to upgrade."
    end

    def validate!
      unless @replace.is_a?(Hash)
        abort "#{color(:red)}Error:#{reset} 'edit' must be a mapping of filename to list of edits"
      end

      @replace.each do |file, entries|
        unless entries.is_a?(Array)
          abort "#{color(:red)}Error:#{reset} 'edit.#{file}' must be a list of edits"
        end

        entries.each do |entry|
          unless entry.is_a?(Hash)
            abort "#{color(:red)}Error:#{reset} each edit in 'edit.#{file}' must be a mapping"
          end

          if entry.key?("upsert") && !entry.key?("with")
            abort "#{color(:red)}Error:#{reset} 'upsert' in 'edit.#{file}' requires a 'with' value"
          end
        end
      end

      unless @setup.nil? || @setup.is_a?(String)
        abort "#{color(:red)}Error:#{reset} 'setup' must be a string"
      end
    end
  end
end

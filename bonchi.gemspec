require_relative "lib/bonchi/version"

Gem::Specification.new do |spec|
  spec.name = "bonchi"
  spec.version = Bonchi::VERSION
  spec.authors = ["Gert Goet"]
  spec.summary = "Git worktree manager"
  spec.description = "Manage git worktrees with automatic port allocation, file copying, and setup commands"
  spec.homepage = "https://github.com/eval/bonchi"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "https://github.com/eval/bonchi/issues"
  spec.metadata["changelog_uri"] = "https://github.com/eval/bonchi/blob/main/CHANGELOG.md"

  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "exe/*", "LICENSE.txt", "README.md", "CHANGELOG.md"]
  spec.bindir = "exe"
  spec.executables = ["bonchi"]

  spec.add_dependency "thor", "~> 1.0"
end

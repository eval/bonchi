require "json"
require "shellwords"

module Bonchi
  module Git
    module_function

    def current_branch(worktree = nil)
      dir = worktree || Dir.pwd
      `git -C #{dir.shellescape} rev-parse --abbrev-ref HEAD`.strip
    end

    def repo_name
      url = `git remote get-url origin 2>/dev/null`.strip
      base = url.empty? ? `git rev-parse --show-toplevel`.strip : url
      File.basename(base, ".git")
    end

    def default_base_branch
      ref = `git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null`.strip
      return ref.sub(%r{^refs/remotes/origin/}, "") unless ref.empty?

      # origin/HEAD is unset (no remote, or the remote was added by hand
      # instead of cloned): guess from what exists locally.
      configured = `git config init.defaultBranch 2>/dev/null`.strip
      candidates = [configured, "main", "master"].reject(&:empty?).uniq
      candidates.find { |name| branch_exists?(name) } || main_worktree_branch || "main"
    end

    # Branch checked out in the main worktree, nil when its HEAD is detached.
    def main_worktree_branch
      branch = `git -C #{main_worktree.shellescape} symbolic-ref --quiet --short HEAD 2>/dev/null`.strip
      branch.empty? ? nil : branch
    end

    def main_worktree
      `git worktree list --porcelain`.lines.first.sub("worktree ", "").strip
    end

    def toplevel
      root = `git rev-parse --show-toplevel 2>/dev/null`.strip
      root.empty? ? nil : root
    end

    # Worktrees in creation order: main first, then linked worktrees sorted
    # by the time git registered them (`git worktree list` sorts by path).
    def worktree_list
      main, *linked = `git worktree list`.lines.map(&:strip).reject(&:empty?)
      return [] unless main

      created = worktree_created_at
      [main, *linked.sort_by { |line| created.fetch(line.split(/\s+/).first, Time.at(0)) }]
    end

    # Maps each linked worktree path to the mtime of its `gitdir` admin file,
    # which git writes once when the worktree is added.
    def worktree_created_at
      common_dir = File.expand_path(`git rev-parse --git-common-dir`.strip)
      Dir.glob(File.join(common_dir, "worktrees", "*", "gitdir")).to_h do |file|
        [File.dirname(File.read(file).strip), File.mtime(file)]
      end
    end

    def worktree_branches
      worktree_list.filter_map { |line| line[/\[([^\]]+)\]/, 1] }
    end

    def worktree_path_for(branch)
      line = `git worktree list`.lines.find { |l| l.include?("[#{branch}]") }
      line&.split(/\s+/)&.first
    end

    def branch_exists?(branch)
      system("git show-ref --verify --quiet refs/heads/#{branch.shellescape}") ||
        system("git show-ref --verify --quiet refs/remotes/origin/#{branch.shellescape}")
    end

    def worktree_add(path, branch)
      system("git", "worktree", "add", path, branch) || abort("Failed to add worktree")
    end

    def worktree_add_new_branch(path, branch, base)
      system("git", "worktree", "add", path, "-b", branch, base) || abort("Failed to add worktree")
    end

    def worktree_remove(path, force: false)
      cmd = ["git", "worktree", "remove"]
      cmd << "--force" if force
      cmd << path
      system(*cmd) || abort("Failed to remove worktree")
    end

    def worktree_prune
      system("git", "worktree", "prune")
    end

    def clean?(worktree)
      `git -C #{worktree.shellescape} status --porcelain`.strip.empty?
    end

    def merged?(branch, into: default_base_branch)
      locally_merged?(branch, into: into) ||
        remotely_merged?(branch, into: into)
    end

    def locally_merged?(branch, into: default_base_branch)
      system("git", "merge-base", "--is-ancestor", branch, into)
    end

    def remotely_merged?(branch, into: default_base_branch)
      system("git", "merge-base", "--is-ancestor", branch, "origin/#{into}")
    end

    def delete_branch(branch, force: false)
      flag = (force || !locally_merged?(branch)) ? "-D" : "-d"
      system("git", "branch", flag, branch) || abort("Failed to delete branch: #{branch}")
    end

    def fetch_pr(pr_number)
      system("git", "fetch", "origin", "pull/#{pr_number}/head:pr-#{pr_number}")
    end

    # Where a PR's head branch lives.
    #   branch   - name of the head branch
    #   fork_url - git URL of the fork, nil for a PR from a branch on origin
    #   can_push - whether we may push to it (always true on origin; for a
    #              fork only with "Allow edits from maintainers")
    # keyword_init is needed on Ruby 3.1, which the gemspec still supports.
    PrHead = Struct.new(:branch, :fork_url, :can_push, keyword_init: true) # rubocop:disable Style/RedundantStructKeywordInit

    # Returns a PrHead, or nil when gh can't tell or the fork is gone.
    def pr_head(pr_number)
      fields = "headRefName,isCrossRepository,maintainerCanModify,headRepository,headRepositoryOwner"
      data = JSON.parse(`gh pr view #{pr_number} --json #{fields} 2>/dev/null`)
      branch = data["headRefName"]
      return nil if branch.nil? || branch.empty?
      return PrHead.new(branch: branch, fork_url: nil, can_push: true) unless data["isCrossRepository"]

      owner = data.dig("headRepositoryOwner", "login")
      name = data.dig("headRepository", "name")
      return nil unless owner && name

      origin = `git remote get-url origin 2>/dev/null`.strip
      PrHead.new(branch: branch, fork_url: fork_url(origin, owner, name), can_push: data["maintainerCanModify"] == true)
    rescue JSON::ParserError
      nil
    end

    # The fork's URL in the same style (ssh/https, host) as origin's: swaps
    # the trailing owner/repo of origin's URL. Falls back to GitHub over
    # https when origin isn't a URL with a host.
    def fork_url(origin_url, owner, name)
      fallback = "https://github.com/#{owner}/#{name}.git"
      return fallback unless origin_url.match?(%r{\A(\w+://|[^/\s]+@[^/\s]+:)})

      swapped = origin_url.sub(%r{[^/:]+/[^/]+?(?:\.git)?/?\z}, "#{owner}/#{name}.git")
      (swapped == origin_url) ? fallback : swapped
    end

    # Make pr-<n> track the PR's head branch (on origin, or on the fork it
    # comes from), so `git pull` works. Returns the PrHead when tracking was
    # set up, nil otherwise.
    def set_pr_upstream(pr_number)
      head = pr_head(pr_number)
      return nil unless head

      remote = head.fork_url || "origin"
      unless head.fork_url
        # `fetch_pr` only fetches pull/<n>/head, so origin/<branch> may not
        # exist locally yet. Fetch it so status and `@{upstream}` work.
        system("git", "fetch", "--quiet", "origin",
          "+refs/heads/#{head.branch}:refs/remotes/origin/#{head.branch}")
      end

      # Written directly instead of `git branch --set-upstream-to`: that needs
      # a remote-tracking branch, which a fork URL doesn't have and which
      # origin lacks when its fetch refspec doesn't cover the branch
      # (e.g. a --single-branch clone).
      local = "pr-#{pr_number}"
      ok = system("git", "config", "branch.#{local}.remote", remote) &&
        system("git", "config", "branch.#{local}.merge", "refs/heads/#{head.branch}")
      return nil unless ok

      puts "Upstream set to #{head.fork_url ? "#{head.branch} on #{remote}" : "origin/#{head.branch}"}"
      head
    end

    def worktree_dir(branch)
      File.join(GlobalConfig.new.worktree_root, repo_name, branch)
    end
  end
end

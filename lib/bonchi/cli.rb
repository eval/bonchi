require "thor"

module Bonchi
  class CLI < Thor
    include Colors

    def self.exit_on_failure?
      true
    end

    desc "version", "Print version"
    def version
      puts "bonchi #{VERSION}"
    end
    map "--version" => :version
    map "-v" => :version

    desc "switch BRANCH", "Switch to branch in worktree"
    long_desc <<~DESC
      Create a worktree for a branch and cd into it.
      If a worktree for BRANCH already exists, switches to it instead.

      Use -c to create a new branch (like git switch -c). Use --base to specify
      the base branch (defaults to the repository's default branch, e.g. main).

      When a .worktree.yml exists in the new worktree or in the main worktree,
      setup runs automatically.
      Skip with --no-setup, or use --upto STEP to run only up to a specific step.

      Aliases: sw, create (implies -c)
    DESC
    option :c, type: :boolean, default: false, desc: "Create a new branch"
    option :base, type: :string, desc: "Base branch for -c (default: repository default branch)"
    option :setup, type: :boolean, default: true, desc: "Run setup after creating worktree"
    option :upto, type: :string, desc: "Run setup steps up to and including STEP (copy, link, ports, edit, pre_setup, setup)"
    def switch(branch)
      abort "Error: --base requires -c flag" if options[:base] && !options[:c]

      existing = Git.worktree_path_for(branch)
      if existing
        puts "Worktree already exists: #{existing}"
        signal_cd(existing)
        return
      end

      path = Git.worktree_dir(branch)

      if options[:c] && !Git.branch_exists?(branch)
        base = options[:base] || Git.default_base_branch
        Git.worktree_add_new_branch(path, branch, base)
      elsif options[:c] || Git.branch_exists?(branch)
        Git.worktree_add(path, branch)
      else
        abort "Error: Branch '#{branch}' does not exist\nUse 'bonchi switch -c #{branch}' to create a new branch"
      end

      puts "Worktree created at: #{path}"
      signal_cd(path)

      if options[:setup] && Config.exist_for?(path)
        puts ""
        Setup.new(worktree: path).run(upto: options[:upto])
      end
    end

    desc "create BRANCH [BASE]", "Create new branch + worktree (alias for switch -c)"
    option :setup, type: :boolean, default: true, desc: "Run setup after creating worktree"
    option :upto, type: :string, desc: "Run setup steps up to and including STEP (copy, link, ports, edit, pre_setup, setup)"
    def create(branch, base = nil)
      invoke :switch, [branch], c: true, base: base, setup: options[:setup], upto: options[:upto]
    end

    desc "pr NUMBER_OR_URL", "Checkout GitHub PR in worktree"
    long_desc <<~DESC
      Fetch a GitHub pull request and switch to it in a new worktree.
      Accepts a PR number (e.g. 123) or a full GitHub PR URL.
      Like `bonchi switch`, but fetches the PR first.

      The worktree branch will be named pr-<number>.
      If the worktree already exists, switches to it instead.

      The branch tracks the PR's head branch, on origin or on the fork the PR
      comes from, so `git pull` works. The command to push to the PR is
      printed; pushing to a fork needs "Allow edits from maintainers" on the PR.

      When a .worktree.yml exists in the new worktree or in the main worktree,
      setup runs automatically.
      Skip with --no-setup, or use --upto STEP to run only up to a specific step.
    DESC
    option :setup, type: :boolean, default: true, desc: "Run setup after creating worktree"
    option :upto, type: :string, desc: "Run setup steps up to and including STEP (copy, link, ports, edit, pre_setup, setup)"
    def pr(input)
      pr_number = extract_pr_number(input)
      branch = "pr-#{pr_number}"
      path = Git.worktree_dir(branch)

      existing = Git.worktree_path_for(branch)
      if existing
        puts "Worktree already exists: #{existing}"
        signal_cd(existing)
        return
      end

      Git.fetch_pr(pr_number)
      Git.worktree_add(path, branch)
      head = Git.set_pr_upstream(pr_number)
      puts "PR ##{pr_number} checked out at: #{path}"
      puts pr_push_hint(head) if head

      signal_cd(path)

      if options[:setup] && Config.exist_for?(path)
        puts ""
        Setup.new(worktree: path).run(upto: options[:upto])
      end
    end

    desc "init", "Generate a .worktree.yml in the current project"
    long_desc <<~DESC
      Generate a .worktree.yml config file in the current directory with
      sensible defaults. Edit the file to customize which files to copy,
      which ports to allocate, and what setup command to run.
    DESC
    def init
      root = Git.toplevel
      abort "Error: not inside a git repository" unless root
      path = File.join(root, ".worktree.yml")
      if File.exist?(path)
        abort "Error: .worktree.yml already exists"
      end

      File.write(path, WORKTREE_YML_TEMPLATE)
      puts "Created #{path}"
      puts ""
      puts init_next_steps(linked: root != Git.main_worktree)
    end

    desc "setup [-- ARGS...]", "Run setup in current worktree (ports, copy, pre_setup, setup cmd)"
    option :upto, type: :string, desc: "Run steps up to and including STEP (copy, link, ports, edit, pre_setup, setup)"
    def setup(*args)
      Setup.new.run(args, upto: options[:upto])
    end

    desc "main", "Print the path of the main worktree"
    long_desc <<~DESC
      Print the absolute path of the main worktree. Works from any worktree
      and any subdirectory. Useful in scripts: `cd "$(bonchi main)"`.

      `bonchi shellenv` (bash and zsh) keeps `$WORKTREE_MAIN` set to the same
      path in the interactive shell. In zsh it also defines the dynamic named
      directory `~[main]`, which expands to that path and tab-completes.
    DESC
    def main
      abort "Error: not inside a git repository" unless Git.toplevel
      puts Git.main_worktree
    end

    desc "list", "List all worktrees"
    long_desc <<~DESC
      List all worktrees. Non-main branches are annotated with:

      \x5  dirty   — has uncommitted changes or untracked files
      \x5  merged  — branch has been merged into the default branch
    DESC
    def list
      lines = Git.worktree_list
      base = Git.default_base_branch
      home = Dir.home

      lines.each do |line|
        branch = line[/\[([^\]]+)\]/, 1]
        path = line.split(/\s+/).first
        line = line.sub(home, "~")

        unless branch
          puts line
          next
        end

        if branch == base
          puts line
          next
        end

        merged = Git.merged?(branch, into: base)
        clean = Git.clean?(path)
        tags = []
        tags << "#{color(:yellow)}dirty#{reset}" unless clean
        tags << "#{color(:green)}merged#{reset}" if merged

        if tags.any?
          puts "#{line}  #{tags.join(" ")}"
        else
          puts line
        end
      end
    end

    REMOVE_VARIANTS = <<~DESC
      The three remove commands differ in how much they throw away:

      \x5  remove (rm) — refuses dirty worktrees, keeps unmerged branches
      \x5  rmf — removes dirty worktrees, keeps unmerged branches
      \x5  rmrf — removes dirty worktrees, deletes unmerged branches

      A dirty worktree has uncommitted changes or untracked files; removing
      it discards them. All three delete a merged branch.

      "Merged" means merged into the default branch, locally or on the remote.
      Only the local branch is deleted; remote branches are never touched.
    DESC

    desc "remove BRANCH", "Remove clean worktree; delete merged branch"
    long_desc <<~DESC
      Remove a worktree and its directory. Refuses to remove worktrees
      with uncommitted changes or untracked files unless --force is used
      (`remove --force` is the same as `rmf`).

      If the branch has been merged into the default branch, it is
      automatically deleted. Unmerged branches are kept.

      #{REMOVE_VARIANTS}
    DESC
    option :force, type: :boolean, default: false, desc: "Force removal even with uncommitted changes"
    def remove(branch)
      remove_worktree(branch, force: options[:force], delete_branch: :merged)
    end

    desc "rmf BRANCH", "remove + discard uncommitted changes"
    long_desc <<~DESC
      Remove a worktree and its directory, even when it has uncommitted
      changes or untracked files. Those changes are lost.

      If the branch has been merged into the default branch, it is
      automatically deleted. Unmerged branches are kept.

      #{REMOVE_VARIANTS}
    DESC
    def rmf(branch)
      remove_worktree(branch, force: true, delete_branch: :merged)
    end

    desc "rmrf BRANCH", "rmf + delete branch even if unmerged"
    long_desc <<~DESC
      Remove a worktree and its directory, even when it has uncommitted
      changes or untracked files, and delete its branch whether merged or
      not. Uncommitted changes are lost, and so are commits that exist
      only on this branch (unless pushed).

      #{REMOVE_VARIANTS}
    DESC
    def rmrf(branch)
      remove_worktree(branch, force: true, delete_branch: :always)
    end

    desc "prune", "Prune stale worktree admin files"
    long_desc <<~DESC
      Clean up stale worktree tracking data. Git internally tracks worktrees in
      .git/worktrees/. When a worktree directory is deleted manually (e.g. rm -rf)
      instead of via `bonchi remove`, the tracking data becomes stale.

      This runs `git worktree prune` to remove those orphaned entries.
    DESC
    def prune
      Git.worktree_prune
      puts "Pruned stale worktree administrative files"
    end

    desc "shellenv", "Output shell function for auto-cd + completions"
    def shellenv
      puts SHELL_ENV
    end

    map "sw" => :switch
    map "ls" => :list
    map "rm" => :remove

    remove_command :tree

    private

    def remove_worktree(branch, force:, delete_branch:)
      path = Git.worktree_path_for(branch)
      abort "Error: No worktree found for branch: #{branch}" unless path

      # Resolve and move to the main worktree first: once the worktree
      # directory is gone, git commands run from inside it fail.
      main = Git.main_worktree
      Dir.chdir(main)

      Git.worktree_remove(path, force: force)
      puts "Removed worktree: #{path}"

      case delete_branch
      when :always
        Git.delete_branch(branch, force: true)
        puts "Deleted branch: #{branch}"
      when :merged
        if Git.merged?(branch)
          Git.delete_branch(branch)
          puts "Deleted merged branch: #{branch}"
        end
      end

      signal_cd(main)
    end

    # git's default push.default (simple) refuses a bare `git push` when the
    # local name (pr-<n>) differs from the upstream name, so spell it out.
    def pr_push_hint(head)
      if head.can_push
        "To push to the PR: git push #{head.fork_url || "origin"} HEAD:#{head.branch}"
      else
        "This PR comes from a fork that doesn't allow edits from maintainers: you can pull, not push."
      end
    end

    def init_next_steps(linked:)
      if linked
        <<~STEPS
          Next steps:
            1. Edit .worktree.yml: files to copy, ports to allocate, the setup command.
            2. Run `bonchi setup` here to try it. This worktree's file is used
               instead of the one in the main worktree.
            3. Iterate: edit the file and re-run. To stop after a step, use
               `bonchi setup --upto STEP`, e.g. `--upto pre_setup`.
               Steps, in order: #{Setup::STEPS.join(", ")}.
            4. Once it works, either:
               - commit it, for everyone working on this repo: worktrees of
                 branches that have the file are set up with it.
               - keep it to yourself: cp .worktree.yml "$(bonchi main)"
        STEPS
      else
        <<~STEPS
          Next steps:
            1. Edit .worktree.yml: files to copy, ports to allocate, the setup command.
            2. Try it: `bonchi create my-branch` makes a worktree and runs setup.
            3. Iterate: the new worktree uses the file here, in the main
               worktree. Edit it and re-run `bonchi setup` in the worktree.
               To stop after a step, use `bonchi setup --upto STEP`, e.g.
               `--upto pre_setup`.
               Steps, in order: #{Setup::STEPS.join(", ")}.
            4. Once it works, commit it for everyone working on this repo, or
               leave it uncommitted to keep it to yourself.
        STEPS
      end
    end

    def signal_cd(path)
      cd_file = ENV["BONCHI_CD_FILE"]
      if cd_file
        File.write(cd_file, path)
      else
        puts "cd #{path}"
      end
    end

    def extract_pr_number(input)
      case input
      when %r{^https://github.com/.*/pull/(\d+)}
        $1
      when /^\d+$/
        input
      else
        abort "Error: Invalid PR number or URL: #{input}"
      end
    end

    WORKTREE_YML_TEMPLATE = <<~YAML
      # Worktree configuration for bonchi.
      # See https://github.com/eval/bonchi

      # Minimum bonchi version required.
      # min_version: #{VERSION}

      # Files to copy from the main worktree before setup.
      # copy:
      #   - .env.local

      # Files to symlink from the main worktree (useful for large directories).
      # link:
      #   - node_modules

      # Env var names to allocate unique ports for (from global pool).
      # ports:
      #   - PORT

      # Edits applied to files. Env vars ($VAR) are expanded.
      # Three actions: regex replace, append, upsert (replace-or-append).
      # edit:
      #   .env.local:
      #     # Replace — short form
      #     - "^PORT=.*": "PORT=$PORT"
      #     # Replace — full form (with optional missing: warn, default: halt)
      #     - match: "^DATABASE_URL=.*"
      #       with: "DATABASE_URL=postgres:///myapp_$WORKTREE_BRANCH_SLUG"
      #       missing: warn
      #     # Append a line unconditionally
      #     - append: "FOO=bar"
      #     # Replace if pattern matches, otherwise append
      #     - upsert: "^DEBUG="
      #       with: "DEBUG=1"

      # Commands to run before the setup command (port env vars are available).
      # pre_setup:
      #   - echo "preparing..."

      # The setup command to run last (none by default).
      # setup: bin/setup
    YAML

    SHELL_ENV = <<~'SHELL'
      bonchi() {
          local bonchi_cd_file="${TMPDIR:-/tmp}/bonchi_cd.$$"
          BONCHI_CD_FILE="$bonchi_cd_file" command bonchi "$@"
          local exit_code=$?
          if [ $exit_code -eq 0 ] && [ -f "$bonchi_cd_file" ]; then
              cd "$(cat "$bonchi_cd_file")"
              rm -f "$bonchi_cd_file"
          fi
          return $exit_code
      }

      # Print the main worktree of the current repo (same source as `bonchi main`).
      # Fails outside a git repo.
      _bonchi_main_worktree() {
          local line
          line=$(git worktree list --porcelain 2>/dev/null | head -n 1)
          [ -n "$line" ] || return 1
          printf '%s\n' "${line#worktree }"
      }

      # Keep $WORKTREE_MAIN pointing at the main worktree of the current repo,
      # or unset it outside a git repo.
      _bonchi_set_worktree_main() {
          if WORKTREE_MAIN=$(_bonchi_main_worktree); then
              export WORKTREE_MAIN
          else
              unset WORKTREE_MAIN
          fi
      }

      # Bash completion
      if [ -n "$BASH_VERSION" ]; then
          _bonchi_complete() {
              local cur prev commands
              COMPREPLY=()
              cur="${COMP_WORDS[COMP_CWORD]}"
              prev="${COMP_WORDS[COMP_CWORD-1]}"
              commands="create switch sw pr setup main list ls remove rm rmf rmrf prune shellenv help"

              if [ $COMP_CWORD -eq 1 ]; then
                  COMPREPLY=( $(compgen -W "$commands" -- "$cur") )
                  return 0
              fi

              case "$prev" in
                  switch|sw|remove|rm|rmf|rmrf)
                      local branches
                      branches=$(git worktree list 2>/dev/null | sed -n 's/.*\[\([^]]*\)\].*/\1/p' | tail -n +2)
                      COMPREPLY=( $(compgen -W "$branches" -- "$cur") )
                      return 0
                      ;;
              esac
          }
          complete -F _bonchi_complete bonchi

          # $WORKTREE_MAIN: refreshed before each prompt. Bash >= 5.1 allows
          # PROMPT_COMMAND to be an array; older versions take a string.
          case "${PROMPT_COMMAND[*]}" in
              *_bonchi_set_worktree_main*) ;;
              *)
                  if [ "${BASH_VERSINFO[0]}" -gt 5 ] || { [ "${BASH_VERSINFO[0]}" -eq 5 ] && [ "${BASH_VERSINFO[1]}" -ge 1 ]; }; then
                      PROMPT_COMMAND+=(_bonchi_set_worktree_main)
                  else
                      PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND; }_bonchi_set_worktree_main"
                  fi
                  ;;
          esac
          _bonchi_set_worktree_main
      fi

      # Zsh completion
      if [ -n "$ZSH_VERSION" ]; then
          _bonchi_complete_zsh() {
              local -a commands branches
              commands=(
                  'create:Create new branch + worktree (alias for switch -c)'
                  'switch:Switch to branch in worktree (-c to create)'
                  'sw:Switch to branch in worktree (-c to create)'
                  'pr:Checkout GitHub PR in worktree'
                  'setup:Run setup in current worktree'
                  'main:Print the path of the main worktree'
                  'list:List all worktrees'
                  'ls:List all worktrees'
                  'remove:Remove clean worktree; delete merged branch'
                  'rm:Remove clean worktree; delete merged branch'
                  'rmf:remove + discard uncommitted changes'
                  'rmrf:rmf + delete branch even if unmerged'
                  'prune:Prune stale worktree admin files'
                  'shellenv:Output shell function for auto-cd'
              )

              if (( CURRENT == 2 )); then
                  _describe 'command' commands
              elif (( CURRENT == 3 )); then
                  case "$words[2]" in
                      switch|sw|remove|rm|rmf|rmrf)
                          branches=(${(f)"$(git worktree list 2>/dev/null | sed -n 's/.*\[\([^]]*\)\].*/\1/p' | tail -n +1)"})
                          _describe 'branch' branches
                          ;;
                  esac
              fi
          }
          compdef _bonchi_complete_zsh bonchi

          # Dynamic named directory: ~[main] expands to the main worktree of
          # the current repo, from any worktree or subdirectory. Tab-completes.
          _bonchi_directory_name() {
              emulate -L zsh
              case "$1" in
                  n)
                      [[ "$2" == main ]] || return 1
                      local d
                      d=$(_bonchi_main_worktree) || return 1
                      typeset -ga reply
                      reply=("$d")
                      return 0
                      ;;
                  c)
                      local expl
                      _wanted dynamic-dirs expl 'bonchi directory' compadd -S ']' main
                      ;;
                  *)
                      return 1
                      ;;
              esac
          }
          autoload -Uz add-zsh-hook
          add-zsh-hook zsh_directory_name _bonchi_directory_name

          # $WORKTREE_MAIN: refreshed on every directory change.
          add-zsh-hook chpwd _bonchi_set_worktree_main
          _bonchi_set_worktree_main
      fi
    SHELL
  end
end

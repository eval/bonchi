## [Unreleased]

### ✨ Features

- `bonchi init` prints next steps after generating `.worktree.yml`: edit, try it in a worktree, how to iterate with `bonchi setup --upto`, commit.

### 🐛 Fixes

- `bonchi create` (and `switch -c`, `list`, `rm`) no longer assume a `main` branch when `origin/HEAD` is unset (no remote, or a remote added by hand). The default base branch then falls back to `init.defaultBranch`, `main` or `master` — whichever exists — and finally the branch of the main worktree. Previously: `fatal: invalid reference: main`.
- `bonchi pr` — upstream tracking is now set even when the PR's head branch was never fetched locally (previously setting it failed and the branch was left without upstream).
- `bonchi pr` — a PR from a fork now tracks its branch on the fork, so `git pull` works. Previously it tried `origin`, and could end up tracking a same-named branch there (e.g. the fork's `main` tracking `origin/main`).
- `bonchi pr` prints the command to push to the PR (`git push <remote> HEAD:<branch>`), since a bare `git push` is refused when the local name `pr-<n>` differs from the upstream name. For a fork that doesn't allow edits from maintainers it says so instead.

## 0.9.1

### 📦 Packaging

- The gem now ships `README.md` and `CHANGELOG.md`.
- Gem metadata: added `bug_tracker_uri`, dropped the duplicate `homepage_uri`.

## 0.9.0

### ✨ Features

- `bonchi main` — print the path of the main worktree, from any worktree or subdirectory.
- `bonchi shellenv` keeps `$WORKTREE_MAIN` set to the main worktree of the current repo in interactive bash and zsh (`ls $WORKTREE_MAIN/plans/<TAB>`).
- zsh: `bonchi shellenv` defines the dynamic named directory `~[main]`, which expands to the main worktree of the current repo and tab-completes (`bat ~[main]/plans/<TAB>`).
- `bonchi list` shows worktrees in creation order (main first) instead of alphabetical path order.
- `bonchi help` spells out the difference between `remove`, `rmf` and `rmrf`; `rmf` and `rmrf` now have their own detailed help.

### 🐛 Fixes

- `bonchi remove` / `rmf` / `rmrf` no longer error when run from inside the worktree being removed.

## 0.8.0

### ✨ Features

- `bonchi init` / `bonchi setup` resolve to the git/worktree root (`git rev-parse --show-toplevel`), so they work from any subdirectory — enabling monorepo layouts with a single root `.worktree.yml`. `init` outside a git repo now errors cleanly.

### 🐛 Fixes

- Port allocation now skips browser-unsafe ports (Chromium's `kRestrictedPorts`, e.g. `4045`/`4190` in the default `4000..5000` range). Previously an allocated port could land on one of these, leaving the dev server reachable on the socket but blocked by the browser with `ERR_UNSAFE_PORT`.

## 0.7.0

### ✨ Features

- `edit` in `.worktree.yml` — alias for `replace` with two new entry shapes:
  - `append: <line>` — unconditionally appends a line to the file
  - `upsert: <pattern>` + `with: <line>` — replaces if pattern matches, otherwise appends
- `bonchi pr` — set upstream tracking on the `pr-<n>` branch so `git pull` works out of the box
- MFA required to publish this gem

### ⚠️ Behavior changes

- `.worktree.yml` in the linked worktree now drives **all** setup steps, not just the tail end. Previously `copy:` and `link:` always came from the main worktree's config while the rest came from the linked one if present — split that produced surprising results. Now: linked config wins entirely if present; main is the fallback. No effect unless you have a linked `.worktree.yml` whose `copy:`/`link:` differs from main's.

## 0.6.0

### ✨ Features

- `bonchi rmf|rmrf` delete branch when locally or remotely merged
- `bonchi list` — annotate worktrees with `dirty` and `merged` status, show `~` for home directory
- `bonchi remove` — automatically delete merged branches on worktree removal
- `rmf` — force-remove a worktree (and merged branch)
- `rmrf` — force-remove a worktree and delete branch regardless of merge status
- `bonchi switch -c` — create a new branch (like `git switch -c`)
- `bonchi create` falls back to existing branch instead of erroring
- `bonchi switch`, `bonchi pr` — run setup automatically when `.worktree.yml` exists
- `merged` detection checks both local and remote base branch
- Shell completions for `rmf`, `rmrf` (bash and zsh)
- `--upto STEP` for `bonchi setup` and `bonchi create` — run setup steps only up to a specific step (copy, link, ports, replace, pre_setup, setup)

## 0.5.0

### ✨ Features

- `min_version` in `.worktree.yml` — abort with upgrade message if bonchi is too old
- [GitHub attestations](https://github.com/eval/bonchi/attestations) for published gems — verify with `gem fetch bonchi -v <version> && gh attestation verify bonchi-<version>.gem --owner eval`

## 0.4.0

### ✨ Features

- `link` directive in `.worktree.yml` — symlink files/directories from the main worktree
- `bonchi remove --force` — force removal of worktrees with uncommitted changes

### 🐛 Fixes

- Ensure parent directories exist before copying/linking files
- `cd` back to main worktree after removing a worktree

## 0.3.0

### ✨ Features

- `replace` in `.worktree.yml` — regex-based find-and-replace in files with env var expansion
  - Short form (`file: [{match: replacement}]`) and full form (`match:`, `with:`, `missing:`)
  - `missing: warn` to warn instead of halt when a match isn't found
- New environment variables: `$WORKTREE_ROOT`, `$WORKTREE_BRANCH`, `$WORKTREE_BRANCH_SLUG`

### ⚠️ Breaking changes

- Renamed env var `$MAIN_WORKTREE` → `$WORKTREE_MAIN`
- Renamed env var `$WORKTREE` → `$WORKTREE_LINKED`

### 🐛 Fixes

- Warn/error on invalid `.worktree.yml` format

## 0.2.0

### ✨ Features

- `bonchi init` — generate a `.worktree.yml` template in the current project
- Global config (`~/.bonchi.yml`) for `worktree_root` setting
- Detailed help for all commands via `bonchi help <command>`
- CI workflow testing Ruby 3.3, 3.4, and head

### 📦 Changes

- Loosen minimum Ruby version to 3.1
- Fancier README with badges and nav

### 🐛 Fixes

- Fix auto-cd not changing directory after create/switch/pr

## 0.1.0

First release

<p align="center">
  <img src="bonchi.svg" alt="Bonchi" width="120">
</p>

<h1 align="center">Bonchi</h1>

<p align="center">
  <strong>Git worktree manager with automatic port allocation, file copying, and project setup</strong>
</p>

<p align="center">
  <a href="https://rubygems.org/gems/bonchi"><img src="https://img.shields.io/gem/v/bonchi.svg?style=flat-square&color=blue" alt="Gem Version"></a>
  <a href="https://github.com/eval/bonchi/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/eval/bonchi/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status"></a>
  <a href="https://rubygems.org/gems/bonchi"><img src="https://img.shields.io/gem/dt/bonchi.svg?style=flat-square&color=orange" alt="Downloads"></a>
  <a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/license-MIT-green.svg?style=flat-square" alt="License"></a>
</p>

<p align="center">
  <a href="#install">Install</a> •
  <a href="#usage">Usage</a> •
  <a href="#project-config">Project Config</a> •
  <a href="#global-config">Global Config</a>
</p>

Inspired by [tree-me](https://github.com/haacked/dotfiles/blob/main/bin/README-tree-me.md).

## Install

```sh
gem install bonchi
```

## Setup

Add to your `~/.zshrc` or `~/.bashrc`:

```sh
source <(bonchi shellenv)
```

This gives you auto-cd (jumps into the worktree after create/switch/pr) and tab completions.

## Usage

```sh
  bonchi init                  # Generate a .worktree.yml in the current project
  bonchi create BRANCH [BASE]  # Create new branch + worktree (alias for switch -c)
  bonchi pr NUMBER_OR_URL      # Checkout GitHub PR in worktree
  bonchi switch BRANCH         # Switch to branch in worktree
  bonchi remove BRANCH         # Remove clean worktree; delete merged branch
  bonchi rmf BRANCH            # remove + discard uncommitted changes
  bonchi rmrf BRANCH           # rmf + delete branch even if unmerged
  bonchi list                  # List all worktrees
  bonchi setup [-- ARGS...]    # Run setup in current worktree (ports, copy, pre_setup, setup cmd)
  bonchi main                  # Print the path of the main worktree
  bonchi shellenv              # Output shell function for auto-cd + completions
  bonchi prune                 # Prune stale worktree admin files
  bonchi version               # Print version
  bonchi help [COMMAND]        # Describe available commands or one specific command
```

Run `bonchi help <command>` for detailed info on any command.

The remove commands only delete local branches; remote branches are never touched.

Worktrees are created at `~/dev/worktrees/<repo>/<branch>`. Customize via global config or `WORKTREE_ROOT` env var (env var takes precedence).

### Referring to the main worktree

`bonchi main` prints the absolute path of the main worktree, from any worktree or subdirectory:

```sh
cd "$(bonchi main)"
```

With `bonchi shellenv` loaded (bash and zsh), `$WORKTREE_MAIN` holds the same path in your interactive shell. Bash refreshes it before each prompt, zsh on every `cd`. Tab completion works through it:

```sh
ls $WORKTREE_MAIN/plans/<TAB>
```

Bash has no equivalent of zsh's `~[main]` below, so the variable is the reference to use there. Completion keeps `$WORKTREE_MAIN` on the command line; with `shopt -s direxpand` in your `.bashrc`, Tab replaces it with the real path.

In zsh, `bonchi shellenv` also defines the dynamic named directory `~[main]`. It resolves at use time, so it always points at the main worktree of the repo you are in, and it tab-completes like any other path:

```sh
bat ~[main]/plans/<TAB>
cd ~[main]
```

Handy for files that live only in the main checkout, like untracked notes or plans. In scripts, prefer `"$(bonchi main)"`, which does not depend on `shellenv`.

## Project config

A `.worktree.yml` in your project describes how a new worktree is set up: files to copy or link, ports to allocate, files to edit, commands to run.

### Getting started

The easiest way to write one is in a worktree, where you can try it right away:

```bash
bonchi create worktree-config   # a worktree to work out the config in
bonchi init                     # generates .worktree.yml and prints next steps
```

Then follow the printed steps: edit the file, run `bonchi setup` to try it (`--upto STEP` stops after a step), and repeat until the worktree comes up the way you want. Once it works, commit the file to share it with everyone working on the repo, or copy it to the main worktree (`cp .worktree.yml "$(bonchi main)"`) to keep it to yourself.

### Reference

An example `.worktree.yml`:

```yaml
min_version: 0.4.0

copy:
  - mise.toml
  - .env.local

link:
  - node_modules
  - vendor/bundle

ports:
  - PORT
  - WEBPACK_PORT

edit:
  mise.toml:
    - "^PORT=.*": "PORT=$PORT"

pre_setup:
  - mise trust

setup: mise exec -- bin/setup
```

| Key | Description |
|-----|-------------|
| `min_version` | Minimum bonchi version required (aborts with upgrade message if not met) |
| `copy` | Files copied from main worktree before setup |
| `link` | Files symlinked from main worktree (useful for large directories like `node_modules`) |
| `ports` | Env var names — unique ports allocated from a global pool |
| `edit` | Edits applied to files: `replace`, `append`, `upsert` — env vars (`$VAR`) are expanded (see below). Aliased as `replace` for backwards compatibility. |
| `pre_setup` | Commands run before the setup command (env vars are available) |
| `setup` | The setup command to run last, e.g. `bin/setup` (none by default) |

`bonchi create` (and `switch`, `pr`) auto-runs setup when `.worktree.yml` exists in the new worktree or in the main worktree. Skip with `--no-setup`, or stop after a step with `--upto STEP` (`copy`, `link`, `ports`, `edit`, `pre_setup`, `setup`).

If `.worktree.yml` exists in the linked worktree, it takes precedence over the main worktree's — useful for trying out config changes in a single worktree without touching main, or for committing a per-branch config. The main worktree's config is the fallback when no local config is present.

To pin every new worktree to its own copy of the config (full isolation, no propagation of later edits in main), add it to `copy:`:

```yaml
copy:
  - .worktree.yml
```

Default is to leave it out, so edits to main's `.worktree.yml` automatically apply to every subsequent `bonchi setup` run.

`bonchi init` and `bonchi setup` resolve to the **git/worktree root** (`git rev-parse --show-toplevel`), so they work from any subdirectory. `init` writes `.worktree.yml` at the root and `setup` anchors all steps there — no need to `cd` to the top first. (`init` outside a git repo errors cleanly.)

### Monorepos

git cannot make a worktree of a subfolder, so a monorepo (e.g. root folders `server/` and `extension/`) becomes a **single** worktree containing all apps, with **one** `.worktree.yml` at the root. Because commands resolve to the git root, `bonchi setup` works the same from `foo/`, `foo/server/`, or anywhere below. Configure per-app concerns with prefixed paths and distinct port names:

```yaml
copy:
  - server/.env
  - extension/.env
ports:
  - SERVER_PORT
  - EXTENSION_PORT
# fan out per-app dev/setup from your own orchestrator
setup: bin/worktree-dev
```

### Edit

Use `edit` to modify files during setup. Three actions are available; entries run in order, so you can interleave them. Env vars (`$VAR`) are expanded in replacement values.

```yaml
edit:
  mise.toml:
    # Replace — short form
    - "^PORT=.*": "PORT=$PORT"

    # Append a line unconditionally
    - append: "FOO=bar"

    # Replace if the regex matches, otherwise append — natural for env vars
    - upsert: "^DATABASE_URL="
      with: "DATABASE_URL=postgres:///myapp_$WORKTREE_BRANCH_SLUG"

  .env.local:
    # Replace — full form (with optional missing: warn, default: halt)
    - match: "^DATABASE_URL=.*"
      with: "DATABASE_URL=postgres:///myapp_$WORKTREE_BRANCH_SLUG"
      missing: warn
```

`replace` works as an alias for `edit` (use one or the other, not both).

### Environment variables

The following env vars are available in `edit` values and `pre_setup` commands:

| Variable | Example | Description |
|----------|---------|-------------|
| `$WORKTREE_MAIN` | `/Users/me/projects/myapp` | Full path to the main worktree |
| `$WORKTREE_LINKED` | `/Users/me/dev/worktrees/myapp/my-feature` | Full path to the linked worktree |
| `$WORKTREE_ROOT` | `/Users/me/dev/worktrees` | Root directory for all worktrees |
| `$WORKTREE_BRANCH` | `feat/new-login` | Branch name |
| `$WORKTREE_BRANCH_SLUG` | `feat_new_login` | Branch name with non-alphanumeric chars replaced by `_` |
| `$PORT`, ... | `4012` | Any port names listed under `ports` |

If a referenced env var is unset, setup aborts.

## Global config

Settings are stored in `~/.bonchi.yml` (or `$XDG_CONFIG_HOME/bonchi/config.yml`):

```yaml
worktree_root: ~/worktrees

port_pool:
  min: 4000
  max: 5000
```

| Key | Description |
|-----|-------------|
| `worktree_root` | Where worktrees are created (default: `~/dev/worktrees`) |
| `port_pool.min` | Minimum port number (default: 4000) |
| `port_pool.max` | Maximum port number (default: 5000) |

Stale port allocations for removed worktrees are pruned automatically.

## Development

```bash
# Setup
bin/setup  # Make sure it exits with code 0

# Run tests
rake

# Run the CLI against the local working tree (from any cwd)
bin/bonchi-dev <command>
```

`bin/bonchi-dev` pins `BUNDLE_GEMFILE` to this project, so it uses the in-progress code instead of the installed `bonchi` gem — handy when testing changes from another directory.

Using [mise](https://mise.jdx.dev/) for env-vars is recommended.

### Installing a local build

To use a checkout (or a worktree of it) as your everyday `bonchi`, with [mise](https://mise.jdx.dev/):

```bash
mise run install-global            # the checkout or worktree you are in
mise run install-global my-branch  # the worktree that has my-branch checked out
```

This builds the gem and installs it into your global Ruby (the one `ruby` resolves to in `$HOME`), not the Ruby this project pins.

Without mise:

```bash
mkdir -p pkg
gem build bonchi.gemspec --output pkg/bonchi-dev.gem
gem install --local pkg/bonchi-dev.gem
```

`rake install` does the same, but needs `bundle install` first. Either way the gem lands in the Ruby that runs `gem` (or `rake`), which is not always the Ruby your `bonchi` command uses. Check with `gem env gemdir` and `which bonchi`.

Shell integration is read at shell startup, so open a new terminal or run `source <(bonchi shellenv)` to pick up changes to it.

### Releasing

1. Update `lib/bonchi/version.rb`  
   ```
   bin/rake 'gem:write_version[0.5.0]'
   # commit&push
   # check CI
   ```
1. Tag
   ```
   gem_push=no bin/rake release
   ```
1. Release workflow from GitHub Actions...
   - ...publishes to RubyGems (with Sigstore attestation)
   - ...creates git GitHub release after successful publish
1. Update `version.rb` for next dev-cycle
   ```
   bin/rake 'gem:write_version[0.6.0.dev]'
   ```

## License

MIT

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "bonchi"

class TestInit < Minitest::Test
  def setup
    @tmpdir = File.realpath(Dir.mktmpdir)
    @main = File.join(@tmpdir, "repo")
    @worktree = File.join(@tmpdir, "feature")
    @orig_pwd = Dir.pwd

    git "init", "-q", "-b", "main", @main
    git "-C", @main, "commit", "-q", "--allow-empty", "-m", "init"
    git "-C", @main, "worktree", "add", "-q", @worktree, "-b", "feature"
  end

  def teardown
    Dir.chdir(@orig_pwd)
    FileUtils.remove_entry(@tmpdir)
  end

  def git(*args)
    system("git", "-c", "user.name=t", "-c", "user.email=t@t", *args, exception: true)
  end

  def test_init_in_main_worktree_prints_next_steps
    Dir.chdir(@main)

    out, = capture_io { Bonchi::CLI.start(["init"]) }

    assert File.exist?(File.join(@main, ".worktree.yml"))
    assert_includes out, "Created #{File.join(@main, ".worktree.yml")}"
    assert_includes out, "Next steps:"
    assert_includes out, "bonchi create my-branch"
    assert_includes out, "Steps, in order: copy, link, ports, edit, pre_setup, setup."
    assert_includes out, "uses the file here, in the main\n     worktree"
  end

  def test_init_in_linked_worktree_prints_next_steps_for_that_worktree
    Dir.chdir(@worktree)

    out, = capture_io { Bonchi::CLI.start(["init"]) }

    assert File.exist?(File.join(@worktree, ".worktree.yml"))
    assert_includes out, "Run `bonchi setup` here"
    refute_includes out, "bonchi create"
    assert_includes out, "bonchi setup --upto STEP"
    assert_includes out, "Steps, in order: copy, link, ports, edit, pre_setup, setup."
    assert_includes out, %(cp .worktree.yml "$(bonchi main)")
  end
end

class TestSetupOnCreate < Minitest::Test
  def setup
    @tmpdir = File.realpath(Dir.mktmpdir)
    @main = File.join(@tmpdir, "repo")
    @orig_pwd = Dir.pwd
    @orig_root = ENV["WORKTREE_ROOT"]
    ENV["WORKTREE_ROOT"] = File.join(@tmpdir, "worktrees")

    git "init", "-q", "-b", "main", @main
    git "-C", @main, "commit", "-q", "--allow-empty", "-m", "init"
    Dir.chdir(@main)
  end

  def teardown
    Dir.chdir(@orig_pwd)
    ENV["WORKTREE_ROOT"] = @orig_root
    %w[WORKTREE_BRANCH WORKTREE_BRANCH_SLUG WORKTREE_MAIN WORKTREE_LINKED].each { |k| ENV.delete(k) }
    FileUtils.remove_entry(@tmpdir)
  end

  def git(*args)
    system("git", "-c", "user.name=t", "-c", "user.email=t@t", *args, exception: true)
  end

  def worktree(branch)
    File.join(@tmpdir, "worktrees", "repo", branch)
  end

  # A config committed on a branch, absent from the main worktree.
  def commit_config_on(branch)
    git "switch", "-q", "-c", branch
    File.write(".worktree.yml", "pre_setup:\n  - touch pre_setup_ran\n")
    git "add", ".worktree.yml"
    git "commit", "-q", "-m", "config"
    git "switch", "-q", "main"
  end

  def test_create_runs_setup_from_config_only_in_new_worktree
    commit_config_on("config")

    capture_subprocess_io { Bonchi::CLI.start(["create", "try", "config"]) }

    assert File.exist?(File.join(worktree("try"), "pre_setup_ran"))
  end

  def test_create_runs_setup_from_config_only_in_main_worktree
    File.write(".worktree.yml", "pre_setup:\n  - touch pre_setup_ran\n")

    capture_subprocess_io { Bonchi::CLI.start(["create", "try"]) }

    assert File.exist?(File.join(worktree("try"), "pre_setup_ran"))
  end

  def test_create_skips_setup_without_any_config
    out, = capture_subprocess_io { Bonchi::CLI.start(["create", "try"]) }

    assert Dir.exist?(worktree("try"))
    refute_includes out, "Setting up worktree"
  end
end

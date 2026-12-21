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
    assert_includes out, "in the\n     main worktree"
  end

  def test_init_in_linked_worktree_prints_next_steps_for_that_worktree
    Dir.chdir(@worktree)

    out, = capture_io { Bonchi::CLI.start(["init"]) }

    assert File.exist?(File.join(@worktree, ".worktree.yml"))
    assert_includes out, "Run `bonchi setup` here"
    refute_includes out, "bonchi create"
  end
end

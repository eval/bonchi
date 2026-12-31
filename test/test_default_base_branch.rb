require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "bonchi"

class TestDefaultBaseBranch < Minitest::Test
  def setup
    @tmpdir = File.realpath(Dir.mktmpdir)
    @repo = File.join(@tmpdir, "repo")
    @orig_pwd = Dir.pwd
    # Keep the user's init.defaultBranch out of the tests.
    @orig_global = ENV["GIT_CONFIG_GLOBAL"]
    ENV["GIT_CONFIG_GLOBAL"] = File::NULL
  end

  def teardown
    Dir.chdir(@orig_pwd)
    ENV["GIT_CONFIG_GLOBAL"] = @orig_global
    FileUtils.remove_entry(@tmpdir)
  end

  def git(*args)
    system("git", "-c", "user.name=t", "-c", "user.email=t@t", *args, exception: true)
  end

  def init_repo(branch)
    git "init", "-q", "-b", branch, @repo
    git "-C", @repo, "commit", "-q", "--allow-empty", "-m", "init"
    Dir.chdir(@repo)
  end

  def test_uses_origin_head_when_set
    origin = File.join(@tmpdir, "origin")
    git "init", "-q", "-b", "develop", origin
    git "-C", origin, "commit", "-q", "--allow-empty", "-m", "init"
    git "clone", "-q", origin, @repo
    Dir.chdir(@repo)
    git "switch", "-q", "-c", "main"

    assert_equal "develop", Bonchi::Git.default_base_branch
  end

  def test_falls_back_to_main_without_remote
    init_repo("main")
    assert_equal "main", Bonchi::Git.default_base_branch
  end

  def test_falls_back_to_master_without_remote
    init_repo("master")
    assert_equal "master", Bonchi::Git.default_base_branch
  end

  def test_prefers_configured_init_default_branch
    init_repo("main")
    git "branch", "trunk"
    git "config", "init.defaultBranch", "trunk"

    assert_equal "trunk", Bonchi::Git.default_base_branch
  end

  def test_falls_back_to_main_worktree_branch
    init_repo("trunk")
    linked = File.join(@tmpdir, "linked")
    git "worktree", "add", "-q", linked, "-b", "feature"
    Dir.chdir(linked)

    assert_equal "trunk", Bonchi::Git.default_base_branch
  end
end

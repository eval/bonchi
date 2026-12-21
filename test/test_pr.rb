require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "bonchi"

class TestPrUpstream < Minitest::Test
  PrHead = Bonchi::Git::PrHead

  def setup
    @tmpdir = File.realpath(Dir.mktmpdir)
    @origin = File.join(@tmpdir, "origin.git")
    @fork = File.join(@tmpdir, "fork.git")
    @seed = File.join(@tmpdir, "seed")
    @repo = File.join(@tmpdir, "repo")
    @orig_pwd = Dir.pwd

    git "init", "-q", "--bare", "-b", "main", @origin
    git "init", "-q", "--bare", "-b", "main", @fork
    git "init", "-q", "-b", "main", @seed
    git "-C", @seed, "commit", "-q", "--allow-empty", "-m", "init"
    git "-C", @seed, "push", "-q", @origin, "main"
    git "-C", @seed, "push", "-q", @fork, "main"

    # Cloned before the PR's branch exists on origin: origin/feature is unknown locally.
    git "clone", "-q", @origin, @repo

    git "-C", @seed, "switch", "-q", "-c", "feature"
    git "-C", @seed, "commit", "-q", "--allow-empty", "-m", "feature"
    git "-C", @seed, "push", "-q", @origin, "feature"
    # The fork's PR branch is its main, one commit ahead of origin's main.
    git "-C", @seed, "push", "-q", @fork, "feature:main"

    git "-C", @repo, "fetch", "-q", "origin", "feature:pr-3"
    Dir.chdir(@repo)
  end

  def teardown
    Dir.chdir(@orig_pwd)
    FileUtils.remove_entry(@tmpdir)
  end

  def git(*args)
    system("git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", *args, exception: true)
  end

  def config(key)
    `git config #{key} 2>/dev/null`.strip
  end

  def set_upstream(head)
    result = nil
    out = nil
    Bonchi::Git.stub(:pr_head, head) do
      out, = capture_io { result = Bonchi::Git.set_pr_upstream("3") }
    end
    [result, out]
  end

  def test_sets_upstream_when_head_branch_was_not_fetched_yet
    result, = set_upstream(PrHead.new(branch: "feature", fork_url: nil, can_push: true))

    assert_equal "feature", result.branch
    assert_equal "origin/feature", `git rev-parse --abbrev-ref pr-3@{upstream}`.strip
  end

  def test_sets_upstream_in_single_branch_clone
    single = File.join(@tmpdir, "single")
    git "clone", "-q", "--single-branch", "--branch", "main", @origin, single
    git "-C", single, "fetch", "-q", "origin", "feature:pr-3"
    Dir.chdir(single)

    set_upstream(PrHead.new(branch: "feature", fork_url: nil, can_push: true))

    assert_equal "origin", config("branch.pr-3.remote")
    assert_equal "refs/heads/feature", config("branch.pr-3.merge")
  end

  # The fork's head branch is called main; origin has a main too.
  def test_fork_pr_tracks_the_fork_not_origin
    result, out = set_upstream(PrHead.new(branch: "main", fork_url: @fork, can_push: true))

    assert_equal @fork, result.fork_url
    assert_equal @fork, config("branch.pr-3.remote")
    assert_equal "refs/heads/main", config("branch.pr-3.merge")
    assert_includes out, "main on #{@fork}"
  end

  def test_fork_pr_pulls_from_and_pushes_to_the_fork
    set_upstream(PrHead.new(branch: "main", fork_url: @fork, can_push: true))
    git "switch", "-q", "pr-3"

    # A new commit lands on the fork's branch; a bare `git pull` picks it up.
    git "-C", @seed, "commit", "-q", "--allow-empty", "-m", "more"
    git "-C", @seed, "push", "-q", @fork, "feature:main"
    git "pull", "-q", "--ff-only"
    assert_equal `git -C #{@fork} rev-parse main`, `git rev-parse HEAD`

    # The hinted push command updates the fork, and leaves origin's main alone.
    origin_main = `git -C #{@origin} rev-parse main`
    git "commit", "-q", "--allow-empty", "-m", "maintainer edit"
    hint = Bonchi::CLI.new.send(:pr_push_hint, PrHead.new(branch: "main", fork_url: @fork, can_push: true))
    command = hint[/git push .*/]
    system("#{command} --quiet", exception: true)

    assert_equal `git rev-parse HEAD`, `git -C #{@fork} rev-parse main`
    assert_equal origin_main, `git -C #{@origin} rev-parse main`
  end

  def test_no_upstream_when_gh_gives_nothing
    result, = set_upstream(nil)

    assert_nil result
    assert_equal "", config("branch.pr-3.remote")
  end
end

class TestPrPushHint < Minitest::Test
  PrHead = Bonchi::Git::PrHead

  def hint(head)
    Bonchi::CLI.new.send(:pr_push_hint, head)
  end

  def test_branch_on_origin
    assert_equal "To push to the PR: git push origin HEAD:feature",
      hint(PrHead.new(branch: "feature", fork_url: nil, can_push: true))
  end

  def test_fork_that_allows_maintainer_edits
    assert_equal "To push to the PR: git push git@github.com:alice/bonchi.git HEAD:main",
      hint(PrHead.new(branch: "main", fork_url: "git@github.com:alice/bonchi.git", can_push: true))
  end

  def test_fork_that_does_not_allow_maintainer_edits
    text = hint(PrHead.new(branch: "main", fork_url: "git@github.com:alice/bonchi.git", can_push: false))

    refute_includes text, "git push"
    assert_includes text, "doesn't allow edits from maintainers"
  end
end

class TestForkUrl < Minitest::Test
  def fork_url(origin)
    Bonchi::Git.fork_url(origin, "alice", "bonchi-fork")
  end

  def test_follows_the_style_of_origin
    assert_equal "git@github.com:alice/bonchi-fork.git", fork_url("git@github.com:eval/bonchi.git")
    assert_equal "https://github.com/alice/bonchi-fork.git", fork_url("https://github.com/eval/bonchi.git")
    assert_equal "https://github.com/alice/bonchi-fork.git", fork_url("https://github.com/eval/bonchi")
    assert_equal "ssh://git@ghe.example.com/alice/bonchi-fork.git", fork_url("ssh://git@ghe.example.com/eval/bonchi.git")
  end

  def test_falls_back_to_github_https
    assert_equal "https://github.com/alice/bonchi-fork.git", fork_url("")
    assert_equal "https://github.com/alice/bonchi-fork.git", fork_url("/some/local/path")
  end
end

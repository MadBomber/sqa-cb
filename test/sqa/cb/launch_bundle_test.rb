# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class LaunchBundleTest < Minitest::Test
  LaunchBundle = SQA::CB::LaunchBundle

  def setup
    @root = Dir.mktmpdir("sqa-cb-launch")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def touch(name) = File.join(@root, name).tap { FileUtils.touch(it) }

  def test_an_installed_gem_has_no_gemfile_to_activate
    assert_nil LaunchBundle.gemfile_path(@root, "Gemfile.local")
    assert_nil LaunchBundle.activate!(@root, env: {})
  end

  def test_a_checkout_defaults_to_its_gemfile
    gemfile = touch("Gemfile")

    assert_equal gemfile, LaunchBundle.gemfile_path(@root, nil)
    assert_equal gemfile, LaunchBundle.gemfile_path(@root, "  ")
  end

  def test_a_relative_name_resolves_against_the_checkout_not_the_cwd
    touch("Gemfile")
    local = touch("Gemfile.local")

    Dir.chdir(Dir.tmpdir) do
      assert_equal local, LaunchBundle.gemfile_path(@root, "Gemfile.local")
    end
  end

  def test_an_absolute_path_is_kept
    touch("Gemfile")
    elsewhere = touch("Other.gemfile")

    assert_equal elsewhere, LaunchBundle.gemfile_path(@root, elsewhere)
  end

  def test_a_name_the_checkout_lacks_falls_back_to_the_gemfile
    gemfile = touch("Gemfile")

    assert_equal gemfile, LaunchBundle.gemfile_path(@root, "Gemfile.local")
  end
end

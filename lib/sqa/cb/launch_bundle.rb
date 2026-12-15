# frozen_string_literal: true

module SQA
  module CB
    # Decides which Gemfile, if any, `bin/sqa-cb` activates before it loads
    # anything else. Mirrors sqa-cli's SQA::CLI::LaunchBundle.
    #
    # Run from a checkout, the launcher has to activate the repo's bundle:
    # without it neither `lib/` nor the sibling `../sqa` checkout (dev bundle
    # mode) is on the load path, and `require "sqa/cb"` fails.
    #
    # The workspace's direnv exports BUNDLE_GEMFILE as a bare relative name
    # ("Gemfile" or "Gemfile.local"), which Bundler would resolve against the
    # current directory; it is resolved against the checkout here instead, so
    # the launcher works from any directory.
    #
    # An installed gem ships no Gemfile; RubyGems has already activated its
    # dependencies and there is nothing to do.
    #
    # This file must stay free of dependencies: it runs before the bundle is active.
    module LaunchBundle
      module_function

      # @param repo_root [String] directory holding bin/ and lib/
      # @param env_value [String, nil] raw BUNDLE_GEMFILE from the environment
      # @return [String, nil] absolute Gemfile path, or nil for an installed gem
      def gemfile_path(repo_root, env_value)
        default = File.join(repo_root, "Gemfile")
        return nil unless File.exist?(default)

        name = env_value.to_s.strip
        return default if name.empty?

        path = File.absolute_path?(name) ? name : File.join(repo_root, name)
        File.exist?(path) ? path : default
      end

      # Activates the checkout's bundle, if there is one.
      #
      # @param repo_root [String]
      # @param env [Hash] environment to read and update (ENV by default)
      # @return [String, nil] the Gemfile activated, or nil if none was
      def activate!(repo_root, env: ENV)
        gemfile = gemfile_path(repo_root, env["BUNDLE_GEMFILE"])
        return nil unless gemfile

        env["BUNDLE_GEMFILE"] = gemfile
        require "bundler/setup"
        gemfile
      end
    end
  end
end

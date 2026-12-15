# frozen_string_literal: true

require_relative "lib/sqa/cb/version"

Gem::Specification.new do |spec|
  spec.name     = "sqa-cb"
  spec.version  = SQA::CB::VERSION
  spec.authors  = ["Dewayne VanHoozer"]
  spec.email    = ["dvanhoozer@gmail.com"]

  spec.summary  = "Crystal Ball: OHLC price projections replayed from a stock's own past moves"
  spec.description = <<~DESC
    SQA::CB reads a stock's daily open/high/low/close history through the sqa
    gem's market store, takes the day-over-day percentage changes the stock
    made around the same time one year ago, and compounds them forward from
    its latest bar. Each price array is projected on its own. Source windows
    around the same date in each of several past years give several
    forward-looking trends plus a low/median/high range for every day of the
    period. An educational tool, not a prediction.
  DESC

  spec.homepage = "https://github.com/MadBomber/sqa-cb"
  spec.license  = "MIT"
  spec.required_ruby_version = ">= 4.0" # matches sqa; the code also uses `it` (3.4+)

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"]   = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  # An allowlist, not a blocklist: only the library, the one published
  # executable, and the docs ship. bin/console and bin/setup are dev-only.
  spec.files = Dir.chdir(__dir__) do
    Dir[
      "lib/**/*.rb",
      "bin/sqa-cb",
      "README.md",
      "LICENSE.txt",
      "CHANGELOG.md"
    ].select { File.file?(it) }
  end
  spec.bindir        = "bin"
  spec.executables   = ["sqa-cb"]
  spec.require_paths = ["lib"]

  # All market data comes through sqa's store (SQA::Store.market); sqa-cb
  # never opens sqa.db itself.
  spec.add_dependency "sqa", ">= 0.0.39"
  # The outlook (probabilities over five outcomes) is sqa-bi's Bayesian predictor.
  spec.add_dependency "sqa-bi", ">= 0.1.1"

  spec.add_development_dependency "debug_me"
  spec.add_development_dependency "flay"
  spec.add_development_dependency "flog"
  spec.add_development_dependency "minitest", "~> 6.0" # 6.x ships the `minitest` executable asgard test runs
  spec.add_development_dependency "minitest-reporters"
  spec.add_development_dependency "racc"  # flog/flay transitively need this on Ruby 4+
  spec.add_development_dependency "reek"  # code smell gate (asgard reek_check)
  spec.add_development_dependency "rubocop"
  spec.add_development_dependency "simplecov"
end

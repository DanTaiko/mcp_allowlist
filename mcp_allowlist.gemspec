require_relative "lib/mcp_allowlist/version"

Gem::Specification.new do |spec|
  spec.name = "mcp_allowlist"
  spec.version = McpAllowlist::VERSION
  spec.authors = [ "Konstantin Nechepurenko" ]
  spec.summary = "A read-only MCP server for Rails that sends a language model only what an allow-list names."
  spec.description = "Per-request tool selection by the caller's rights, an allow-list projection of every " \
                     "tool answer with pluggable transforms (text scrubbing with pii_scrub_ru by default), " \
                     "fixed refusal sentences, and a call log that never writes argument values."
  spec.license = "MIT"
  spec.homepage = "https://github.com/DanTaiko/mcp_allowlist"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 3.3"
  # Read from the gem folder, so the list is the same whatever folder loads this gemspec.
  spec.files = Dir.chdir(__dir__) { Dir["lib/**/*.rb", "CHANGELOG.md", "LICENSE", "README.md"] }
  spec.require_paths = [ "lib" ]

  spec.add_dependency "activesupport", ">= 7.1"
  spec.add_dependency "mcp", "~> 1.13"
  spec.add_dependency "pii_scrub_ru", "~> 0.1"
end

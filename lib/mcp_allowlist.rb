require "json"
require "logger"
require "mcp"
require "pii_scrub_ru"
require "active_support"
require "active_support/core_ext/hash/indifferent_access"

require_relative "mcp_allowlist/version"
require_relative "mcp_allowlist/configuration"
require_relative "mcp_allowlist/projection"
require_relative "mcp_allowlist/projected"
require_relative "mcp_allowlist/call_log"
require_relative "mcp_allowlist/tool"
require_relative "mcp_allowlist/registry"
require_relative "mcp_allowlist/endpoint"
require_relative "mcp_allowlist/method_not_allowed"

# A read-only MCP server for a Rails application that sends the language model only what a
# shape allows. Each request gets its own server holding only the tools the caller's rights
# allow; each tool passes its output through an allow-list projection; and no exception
# message, argument value or undeclared field leaves through it.
module McpAllowlist
  class << self
    def configuration = @configuration ||= Configuration.new

    def configure = yield(configuration)

    # For tests.
    def reset! = @configuration = nil
  end
end

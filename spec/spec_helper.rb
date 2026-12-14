require "mcp_allowlist"
require "rack"
require "stringio"

# A caller as the gem sees one: an id and a rights check.
SpecCaller = Struct.new(:id, :keys) do
  def any_authorized?(wanted) = wanted.any? { |key| keys.include?(key) }
end

module McpAllowlistSpecHelpers
  def rpc_request(body, host: "example.test", method: "POST")
    env = Rack::MockRequest.env_for(
      "http://#{host}/mcp", method: method, input: body.to_json,
      "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json, text/event-stream"
    )
    Rack::Request.new(env)
  end

  def call_endpoint(caller:, registry:, body:)
    status, _headers, rack_body = McpAllowlist::Endpoint.call(
      request: rpc_request(body), caller: caller, registry: registry, name: "spec", version: "1.0"
    )
    text = +""
    rack_body.each { |part| text << part }
    [ status, text.empty? ? nil : JSON.parse(text) ]
  end

  def tool_call(name, arguments = {}, id: 1)
    { jsonrpc: "2.0", id: id, method: "tools/call", params: { name: name, arguments: arguments } }
  end
end

RSpec.configure do |config|
  config.include McpAllowlistSpecHelpers
  config.before do
    McpAllowlist.reset!
    PiiScrubRu.reset!
  end
  config.disable_monkey_patching!
  config.order = :random
end

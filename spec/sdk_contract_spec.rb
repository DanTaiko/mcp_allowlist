require "spec_helper"

# Pins every behaviour of the mcp gem this gem relies on. A failure here after an mcp upgrade
# names the behaviour that moved; read the gem's changes before you change this file.
RSpec.describe "the mcp gem contract" do
  let(:echo) do
    Class.new(McpAllowlist::Tool) do
      read_only_tool "contract_echo", title: "Echo", description: "Echoes one declared argument."
      gateless
      arguments({ word: { type: "string", maxLength: 5 } }, required: [ "word" ])

      def perform = record({ word: params[:word] }, { word: :keep })
    end
  end
  let(:caller) { SpecCaller.new(7, []) }
  let(:registry) { McpAllowlist::Registry.new([ echo ]) }

  it "is the version this gem was written against" do
    expect(Gem::Version.new(MCP::VERSION)).to be >= Gem::Version.new("1.13.0")
    expect(Gem::Version.new(MCP::VERSION)).to be < Gem::Version.new("2.0")
  end

  it "lets a subclass keep the SDK's initialize" do
    expect(McpAllowlist::Tool.instance_method(:initialize).owner).not_to eq(McpAllowlist::Tool)
  end

  it "reads the annotations back through Annotations#read_only_hint" do
    expect(echo.annotations_value.read_only_hint).to be(true)
    expect(echo.read_only?).to be(true)
  end

  it "names the tool, its description and its schema in tools/list" do
    _, body = call_endpoint(caller: caller, registry: registry, body: { jsonrpc: "2.0", id: 1, method: "tools/list" })
    tools = body.dig("result", "tools")
    tool = tools.first

    expect(tools.size).to eq(1)

    expect(tool).to include("name" => "contract_echo", "title" => "Echo", "description" => "Echoes one declared argument.")
    expect(tool.dig("inputSchema", "properties").keys).to eq([ "word" ])
  end

  it "answers a tool call with the tool's JSON as one text item" do
    status, body = call_endpoint(caller: caller, registry: registry, body: tool_call("contract_echo", { word: "abc" }))

    expect(status).to eq(200)
    expect(body.dig("result", "isError")).to be(false)
    expect(JSON.parse(body.dig("result", "content", 0, "text"))).to eq("data" => { "word" => "abc" })
  end

  it "passes the server context as a hash the tool reads with fetch" do
    seen = nil
    probe = Class.new(McpAllowlist::Tool) do
      read_only_tool "contract_probe", title: "Probe", description: "Reads the caller."
      gateless
      arguments
      define_method(:perform) do
        seen = caller.id
        record({}, {})
      end
    end
    call_endpoint(caller: caller, registry: McpAllowlist::Registry.new([ probe ]), body: tool_call("contract_probe"))

    expect(seen).to eq(7)
  end

  it "answers an unknown tool with a JSON-RPC error that does not run anything" do
    _, body = call_endpoint(caller: caller, registry: registry, body: tool_call("not_there"))

    expect(body["error"]).to include("code" => -32602)
    expect(body["result"]).to be_nil
  end

  it "refuses a missing required argument before the tool runs" do
    _, body = call_endpoint(caller: caller, registry: registry, body: tool_call("contract_echo", {}))

    expect(body.dig("result", "isError")).to be(true)
  end

  it "refuses an argument that breaks the schema before the tool runs" do
    _, body = call_endpoint(caller: caller, registry: registry, body: tool_call("contract_echo", { word: "far too long" }))

    expect(body.dig("result", "isError")).to be(true)
  end

  it "passes an undeclared argument through to the tool, which this gem then drops" do
    _, body = call_endpoint(caller: caller, registry: registry, body: tool_call("contract_echo", { word: "abc", extra: "x" }))

    expect(JSON.parse(body.dig("result", "content", 0, "text"))).to eq("data" => { "word" => "abc" })
  end

  it "hands an exception the SDK catches outside a tool's rescue to the configured reporter, without its context" do
    reported = []
    McpAllowlist.configuration.error_reporter = ->(error, name) { reported << [ error.message, name ] }
    broken = Class.new(McpAllowlist::Tool) do
      read_only_tool "contract_broken", title: "Broken", description: "Raises before the tool's own rescue."
      gateless
      arguments
      def self.call(**) = raise("outside the tool")
    end
    _, body = call_endpoint(caller: caller, registry: McpAllowlist::Registry.new([ broken ]), body: tool_call("contract_broken"))

    expect(body["error"]).to include("code" => -32603)
    expect(body.to_json).not_to include("outside the tool")
    expect(reported).to eq([ [ "outside the tool", nil ] ])
  end

  it "reports no expected SDK refusal, whose message quotes the model's text" do
    reported = []
    McpAllowlist.configuration.error_reporter = ->(error, name) { reported << [ error, name ] }
    call_endpoint(caller: caller, registry: registry, body: tool_call("Markerov Zinovy"))
    call_endpoint(caller: caller, registry: registry,
                  body: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "contract_echo", arguments: "Markerov" } })

    expect(reported).to be_empty
  end

  it "reports an internal RequestHandlerError as its original error, and one without an original as itself" do
    reported = []
    McpAllowlist.configuration.error_reporter = ->(error, name) { reported << [ error, name ] }
    original = RuntimeError.new("inner")
    wrapped = MCP::Server::RequestHandlerError.new("outer", {}, error_type: :internal_error, original_error: original)
    bare = MCP::Server::RequestHandlerError.new("bare", {}, error_type: :internal_error)
    refusal = MCP::Server::RequestHandlerError.new("Tool not found: Markerov", {}, error_type: :invalid_params)
    reporter = McpAllowlist::Endpoint.sdk_configuration.exception_reporter
    [ wrapped, bare, refusal ].each { |error| reporter.call(error, { request: { name: "Markerov" } }) }

    expect(reported).to eq([ [ original, nil ], [ bare, nil ] ])
  end

  it "marks an error response with the error keyword" do
    response = MCP::Tool::Response.new([ { type: "text", text: "no" } ], error: true)

    expect(response.to_h).to include(isError: true)
  end

  it "refuses a GET of the stateless transport" do
    env = Rack::MockRequest.env_for("http://example.test/mcp", method: "GET", "HTTP_ACCEPT" => "text/event-stream")
    server = MCP::Server.new(name: "spec", tools: [])
    transport = MCP::Server::Transports::StreamableHTTPTransport.new(server, stateless: true, enable_json_response: true)

    expect(transport.handle_request(Rack::Request.new(env)).first).to be >= 400
  end
end

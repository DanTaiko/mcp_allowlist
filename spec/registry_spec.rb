require "spec_helper"

RSpec.describe McpAllowlist::Registry do
  def tool(name, keys)
    Class.new(McpAllowlist::Tool) do
      read_only_tool name, title: name, description: name
      keys.empty? ? gateless : gate(*keys)
      arguments
      def perform = list([], {})
    end
  end

  it "gives each caller only the tools their keys open" do
    open = tool("open_tool", [])
    closed = tool("closed_tool", [ "reports_view" ])
    registry = described_class.new([ open, closed ])

    expect(registry.for(SpecCaller.new(1, [])).map(&:tool_name)).to eq([ "open_tool" ])
    expect(registry.for(SpecCaller.new(1, [ "reports_view" ])).map(&:tool_name)).to eq(%w[open_tool closed_tool])
  end

  it "refuses two tools with one name" do
    expect { described_class.new([ tool("same", []), tool("same", []) ]) }.to raise_error(ArgumentError)
  end

  it "makes a tool the caller may not use unknown to the server" do
    closed = tool("closed_tool", [ "reports_view" ])
    _, body = call_endpoint(caller: SpecCaller.new(1, []), registry: described_class.new([ closed ]), body: tool_call("closed_tool"))

    expect(body["error"]).to include("code" => -32602)
  end

  it "answers 405 for a verb other than POST" do
    status, headers, = McpAllowlist::MethodNotAllowed.call({})

    expect([ status, headers["allow"] ]).to eq([ 405, "POST" ])
  end
end

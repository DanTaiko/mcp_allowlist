module McpAllowlist
  # One MCP request: a server built for this caller with only the tools they may use, run by
  # the SDK's stateless HTTP transport with JSON answers. Returns the Rack triple.
  #
  # The Origin check is switched off (allowed_origins: :any): the host authenticates every
  # request with a bearer key a browser page cannot send on its own, and hosted MCP clients
  # send no fixed Origin. The Host check stays, limited to the request's own host, which the
  # host application already restricts.
  module Endpoint
    def self.call(request:, caller:, registry:, name:, version:, instructions: nil)
      request.body&.rewind
      server = ::MCP::Server.new(name: name, version: version, instructions: instructions,
                                 tools: registry.for(caller), server_context: { caller: caller })
      transport = ::MCP::Server::Transports::StreamableHTTPTransport.new(
        server, stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
                allowed_hosts: [ request.host ], allowed_origins: :any
      )
      transport.handle_request(request)
    end
  end
end

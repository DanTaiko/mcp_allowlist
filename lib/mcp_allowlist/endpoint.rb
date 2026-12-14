module McpAllowlist
  # One MCP request: a server built for this caller with only the tools they may use, run by
  # the SDK's stateless HTTP transport with JSON answers. Returns the Rack triple.
  #
  # The Origin check is switched off (allowed_origins: :any): the host authenticates every
  # request with a bearer key a browser page cannot send on its own, and hosted MCP clients
  # send no fixed Origin. The Host check stays, limited to the request's own host, which the
  # host application already restricts.
  #
  # An exception the SDK catches outside a tool's own rescue goes to the configured error
  # reporter with no tool name. The SDK's context (the request, its arguments among them) is
  # not passed on: it holds text the language model chose. An expected refusal of the SDK
  # (an unknown tool, arguments that are not an object) is a RequestHandlerError of another
  # type than :internal_error; its message quotes the model's text, so it is not reported.
  module Endpoint
    def self.call(request:, caller:, registry:, name:, version:, instructions: nil)
      request.body&.rewind
      server = ::MCP::Server.new(name: name, version: version, instructions: instructions,
                                 tools: registry.for(caller), server_context: { caller: caller },
                                 configuration: sdk_configuration)
      transport = ::MCP::Server::Transports::StreamableHTTPTransport.new(
        server, stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
                allowed_hosts: [ request.host ], allowed_origins: :any
      )
      transport.handle_request(request)
    end

    def self.sdk_configuration
      ::MCP::Configuration.new(exception_reporter: ->(exception, _sdk_context) { report_sdk_exception(exception) })
    end

    def self.report_sdk_exception(exception)
      if exception.is_a?(::MCP::Server::RequestHandlerError)
        return unless exception.error_type == :internal_error

        exception = exception.original_error || exception
      end
      McpAllowlist.configuration.error_reporter.call(exception, nil)
    end
  end
end

module McpAllowlist
  # A Rack endpoint for every verb but POST on the MCP path. Route it before any
  # authentication, so a client probing for a stream gets 405 and not 401.
  MethodNotAllowed = lambda do |_env|
    [ 405, { "allow" => "POST", "content-type" => "text/plain" }, [ "Method Not Allowed" ] ]
  end
end

# mcp_allowlist

A read-only [MCP](https://modelcontextprotocol.io) server for a Rails application that sends
the language model only what an allow-list names. It is built on the official
[mcp](https://rubygems.org/gems/mcp) gem.

- Each request gets its own server with only the tools the caller's rights allow. A tool the
  caller may not use does not exist for that request.
- A tool answers only through `record`, `list` or `search_page`, which pass its data through a
  projection: a shape names every key that may leave and how (`:keep`, `:scrub`, or a
  transform you register). A key the shape does not name is dropped, and a Hash or an Array
  where the shape expects a scalar raises. Any other return value from `perform` is reported
  and answers the failure sentence.
- The meta beside the rows may hold only scalars and one level of Hash of scalars, and is
  meant for counts, ids, dates, flags and paging values. It passes no shape and no scrub, so
  never put text in it.
- A string under `:keep` leaves as it is, unscrubbed. A tool that builds its rows itself is
  responsible for every string it keeps; use `:scrub` for any free text.
- A refusal answers a fixed sentence. An unexpected error is reported to your reporter and
  answers another fixed sentence. No exception message reaches the model.
- One log line per call names the declared arguments and counts the others. It never writes a
  value.

## Installation

```bash
bundle add mcp_allowlist
```

Ruby 3.3 or later, Rails 7.1 or later. Text scrubbing uses
[pii_scrub_ru](https://github.com/DanTaiko/pii_scrub_ru), which is installed with it.

## Usage

```ruby
McpAllowlist.configure do |config|
  config.logger = Rails.logger
  config.not_found_errors = [ ActiveRecord::RecordNotFound ]
  config.fault_handler = ->(error, tool_name) { Rails.error.report(error, context: { tool: tool_name }) }
  # A transform takes scalars unless it says `takes: :hash`. A :hash transform names the keys of
  # the Hash it answers in `returns:`; an answer with another key raises.
  config.transform(:person, takes: :hash, returns: %i[person_id]) do |people|
    people.map { |person| { person_id: person[:id] } }
  end
end

class ListProjects < McpAllowlist::Tool
  read_only_tool "list_projects", title: "Projects", description: "The projects, in id order."
  gate "projects_view"
  arguments(PAGE_PROPERTIES)

  private

  def perform
    projects = Project.order(:id).limit(params[:per].to_i).map { |project| project.as_json(include: :owner) }
    list(projects, { id: :keep, title: :scrub, owner: :person })
  end
end

REGISTRY = McpAllowlist::Registry.new([ ListProjects ])

# In a controller action, after your own authentication. The caller answers `id` and
# `any_authorized?(keys)`.
status, headers, body = McpAllowlist::Endpoint.call(
  request: request, caller: current_caller, registry: REGISTRY, name: "my_app", version: "1"
)
```

Write each tool as `class ListProjects < McpAllowlist::Tool`: the gem's constants, such as
`PAGE_PROPERTIES`, resolve in the class body only in that form, not in a `Class.new` block.

Route the other verbs to `McpAllowlist::MethodNotAllowed`, before your authentication:

```ruby
match "mcp", to: McpAllowlist::MethodNotAllowed, via: %i[get put patch delete]
```

## License

MIT. See `LICENSE`. The `mcp` gem it depends on is under the Apache License 2.0.

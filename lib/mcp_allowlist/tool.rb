module McpAllowlist
  # What every read-only tool shares: its gate, its declared arguments (an argument the schema
  # does not declare never reaches the tool), paging, the projection of its data, and the
  # error handling: a refusal answers a fixed sentence, a missing row answers another, and any
  # other exception is reported and answers a third. No exception message reaches the model.
  #
  # `perform` must return the value of `record`, `list` or `search_page`, a `Projected`; any
  # other value is reported as a fault and answers the failure sentence, so nothing leaves
  # without passing a shape.
  #
  # The SDK calls the class method `call`; this class makes one instance per call with
  # `allocate` and never overrides `initialize`, so nothing of the SDK's own setup is skipped.
  #
  # A caller is any object with `id` and `any_authorized?(keys)`.
  class Tool < ::MCP::Tool
    class Refusal < StandardError; end
    class NotFound < StandardError; end
    class PerformMissing < StandardError; end
    class Unprojected < StandardError; end

    PER_CHOICES = [ 10, 20, 50, 100 ].freeze
    DEFAULT_PER = 20
    MAX_PAGE = 100_000
    PAGE_PROPERTIES = {
      page: { type: "integer", minimum: 1, maximum: MAX_PAGE, description: "Page number, from 1." },
      per: { type: "integer", enum: PER_CHOICES, description: "Rows per page; 20 when omitted." }
    }.freeze

    class << self
      attr_reader :gate_keys, :argument_names

      # Name, title and description, and the annotations every tool of this gem carries.
      def read_only_tool(name, title:, description:)
        tool_name(name)
        title(title)
        description(description)
        read_only_annotations(title: title)
      end

      # The SDK's annotations default to a destructive, open-world tool; a tool of this gem
      # reads only its own application's data.
      def read_only_annotations(title:)
        annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true,
                    open_world_hint: false, title: title)
      end

      def read_only? = annotations_value&.read_only_hint == true

      # The caller needs any one of these keys. An empty list would open the tool to every
      # caller exactly as `gateless` does, so it raises: an open tool says so with `gateless`.
      def gate(*keys)
        keys = keys.flatten
        raise ArgumentError, "gate needs at least one key; use gateless for an open tool" if keys.empty?
        raise ArgumentError, "gate keys must not be blank" if keys.any? { |key| key.nil? || key.to_s.strip.empty? }

        @gate_keys = keys.freeze
      end

      # Every caller may use this tool.
      def gateless = @gate_keys = [].freeze

      def allowed?(caller) = gate_keys.empty? || caller.any_authorized?(gate_keys)

      def arguments(properties = {}, required: [])
        @argument_names = properties.keys.map(&:to_s).freeze
        input_schema({ properties: properties, required: required })
      end

      def call(server_context:, **arguments)
        allocate.tap { |tool| tool.send(:setup, server_context.fetch(:caller), arguments) }.run
      end
    end

    def run
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      outcome = "ok"
      respond(projected!(perform))
    rescue Refusal => refusal
      outcome = "refused"
      refuse(refusal.message)
    rescue NotFound, *McpAllowlist.configuration.not_found_errors
      outcome = "not_found"
      refuse(message(:not_found))
    rescue StandardError => error
      outcome = "failed"
      McpAllowlist.configuration.fault_handler.call(error, self.class.tool_name)
      refuse(message(:failed))
    ensure
      CallLog.write(tool: self.class.tool_name, caller_id: caller.id, declared: declared_names,
                    undeclared_count: @raw_arguments.size - declared_names.size, rows: @rows,
                    outcome: outcome, started_at: started_at)
    end

    private

    attr_reader :caller

    def setup(caller, arguments)
      @caller = caller
      @raw_arguments = arguments.transform_keys(&:to_s)
      @rows = 0
    end

    # A StandardError, so a tool without `perform` is reported and logged as failed.
    def perform = raise(PerformMissing, "#{self.class.tool_name} has no perform")

    def projected!(result)
      return result if result.is_a?(Projected)

      raise Unprojected, "#{self.class.tool_name} returned a #{result.class}, not a projection"
    end

    def declared_names = @raw_arguments.keys & Array(self.class.argument_names)

    # Only the declared arguments, as strings; `per` outside the choices becomes the default.
    def params
      @params ||= begin
        declared = @raw_arguments.slice(*declared_names)
        declared["per"] = DEFAULT_PER unless PER_CHOICES.include?(declared["per"].to_i)
        declared.transform_values { |value| value.is_a?(Array) ? value.map(&:to_s) : value.to_s }
                .with_indifferent_access
      end
    end

    def message(key, **options) = McpAllowlist.configuration.message.call(key, **options)

    def respond(projected) = ::MCP::Tool::Response.new([ { type: "text", text: projected.to_json } ])

    def refuse(sentence) = ::MCP::Tool::Response.new([ { type: "text", text: sentence } ], error: true)

    def refuse!(key, **options) = raise(Refusal, message(key, **options))

    def not_found! = raise(NotFound)

    def id_argument!(name = "id")
      Integer(@raw_arguments.fetch(name).to_s, 10)
    rescue KeyError, ArgumentError
      refuse!(:bad_request)
    end

    def rows_sent(count) = @rows = count

    # Serializer output, or a Hash or Array the tool built, as plain JSON values with symbol
    # keys, the form a projection reads.
    def plain(value) = JSON.parse(value.to_json, symbolize_names: true)

    def project_row(value, shape) = Projection.row(plain(value), shape)
    def project_rows(values, shape) = Projection.rows(plain(values), shape)

    def record(value, shape)
      rows_sent(1)
      projected(data: project_row(value, shape))
    end

    # A whole list; `meta` adds to the total (an `id_page` meta replaces it).
    def list(values, shape, **meta)
      rows_sent(values.size)
      projected(data: project_rows(values, shape), meta: { total: values.size, **meta }.compact)
    end

    # A page of a search object (page, per, total, total_pages), in the search's own order.
    def search_page(search, values, shape, **meta)
      rows_sent(values.size)
      projected(data: project_rows(values, shape),
                meta: { page: search.page, per: search.per, total: search.total, total_pages: search.total_pages, **meta }.compact)
    end

    def projected(data:, meta: nil)
      payload = { data: data }
      payload[:meta] = Projected.check_meta(meta) if meta
      Projected.send(:new, payload)
    end

    # A page of a relation in id order, for a list whose usual order is by a name the model
    # must not see. The relation must answer reorder, offset and limit. Pass the rows and the
    # meta it returns to `list`.
    def id_page(relation, total:)
      page = params[:page].to_i.clamp(1, MAX_PAGE)
      per = params[:per].to_i
      rows = relation.reorder(:id).offset((page - 1) * per).limit(per).to_a
      [ rows, { page: page, per: per, total: total, total_pages: [ (total.to_f / per).ceil, 1 ].max } ]
    end
  end
end

module McpAllowlist
  # The allow-list between a tool's data and the language model. A shape names every key that
  # may leave and how: :keep (a scalar only), the name of a registered transform (:scrub is
  # built in), a nested Hash shape, or [shape] for a list. A key the shape does not name is
  # dropped, so a field the data gains later never leaves until a shape names it. A nested list
  # of rows with an id is re-sorted by id, because a list ordered by a name the shape hides
  # would give the name away by its order.
  class Projection
    SCALARS = [ String, Symbol, Numeric, TrueClass, FalseClass ].freeze

    def self.row(value, shape) = new(shape).call(value)
    def self.rows(values, shape) = new([ shape ], top_list: true).call(values)

    def initialize(shape, top_list: false)
      @shape = shape
      @top_list = top_list
    end

    # Two passes: the first collects every value each transform must see, so a transform runs
    # once per projection; the second builds the result and takes the transformed values back
    # in the same order.
    def call(value)
      pending = Hash.new { |hash, name| hash[name] = [] }
      collect(value, @shape, pending)
      @results = pending.to_h { |name, values| [ name, transform(name, values) ] }
      @cursor = Hash.new(0)
      project(value, @shape, top: @top_list)
    end

    private

    def transform(name, values)
      results = McpAllowlist.configuration.transform_for(name).call(values)
      raise ArgumentError, "transform #{name.inspect} returned #{results.size} values for #{values.size}" if results.size != values.size

      results
    end

    def collect(value, shape, pending)
      return if value.nil?

      case shape
      when :keep then nil
      when Symbol then pending[shape] << value
      when Hash then shape.each { |key, inner| collect(value[key], inner, pending) if value.key?(key) }
      when Array then value.each { |item| collect(item, shape.first, pending) }
      else raise ArgumentError, "unknown shape: #{shape.inspect}"
      end
    end

    def project(value, shape, top: false)
      return nil if value.nil?

      case shape
      when :keep then scalar(value)
      when Symbol then next_result(shape)
      when Hash then shape.each_with_object({}) { |(key, inner), out| out[key] = project(value[key], inner) if value.key?(key) }
      when Array then list(value, shape.first, top)
      end
    end

    def next_result(name)
      index = @cursor[name]
      @cursor[name] += 1
      @results.fetch(name).fetch(index)
    end

    def scalar(value)
      return value if SCALARS.any? { |kind| value.is_a?(kind) }

      raise ArgumentError, "a :keep shape holds a #{value.class}; name its keys instead"
    end

    def list(value, inner, top)
      items = value.map { |item| project(item, inner) }
      return items if top || !items.all? { |item| item.is_a?(Hash) && item.key?(:id) }

      items.sort_by { |item| item[:id].to_i }
    end
  end
end

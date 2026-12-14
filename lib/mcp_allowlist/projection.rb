module McpAllowlist
  # The allow-list between a tool's data and the language model. A shape names every key that
  # may leave and how: :keep (a scalar only), the name of a registered transform (:scrub is
  # built in), a nested Hash shape, or [shape] for a list. A key the shape does not name is
  # dropped, so a field the data gains later never leaves until a shape names it. A nested list
  # of rows with an id is re-sorted by id, because a list ordered by a name the shape hides
  # would give the name away by its order.
  #
  # A value whose structure differs from its shape raises ArgumentError: a Hash or an Array
  # under :keep or under a scalar transform would leave whole, unnamed keys and all.
  class Projection
    SCALARS = [ String, Symbol, Numeric, TrueClass, FalseClass ].freeze

    def self.scalar?(value) = SCALARS.any? { |kind| value.is_a?(kind) }

    def self.row(value, shape) = new(shape).call(value)
    def self.rows(values, shape) = new([ shape ], top_list: true).call(values)

    def initialize(shape, top_list: false)
      @shape = shape
      @top_list = top_list
    end

    # Two passes: the first checks the structure and collects every value each transform must
    # see, so a transform runs once per projection; the second builds the result and takes the
    # transformed values back in the same order.
    def call(value)
      pending = Hash.new { |hash, name| hash[name] = [] }
      collect(value, @shape, pending)
      @results = pending.to_h { |name, values| [ name, transform(name, values) ] }
      @cursor = Hash.new(0)
      project(value, @shape, top: @top_list)
    end

    private

    def transform(name, values)
      results = McpAllowlist.configuration.transform_for(name).callable.call(values)
      raise ArgumentError, "transform #{name.inspect} returned #{results.size} values for #{values.size}" if results.size != values.size

      returns = McpAllowlist.configuration.transform_for(name).returns
      results.each { |result| check_output(name, returns, result) }
    end

    def collect(value, shape, pending)
      return if value.nil?

      case shape
      when :keep then scalar(value)
      when Symbol then pending[shape] << transform_input(shape, value)
      when Hash
        structure(value, Hash, shape)
        shape.each { |key, inner| collect(value[key], inner, pending) if value.key?(key) }
      when Array then structure(value, Array, shape).each { |item| collect(item, shape.first, pending) }
      else raise ArgumentError, "unknown shape: #{shape.inspect}"
      end
    end

    def project(value, shape, top: false)
      return nil if value.nil?

      case shape
      when :keep then value
      when Symbol then next_result(shape)
      when Hash then shape.each_with_object({}) { |(key, inner), out| out[key] = project(value[key], inner) if value.key?(key) }
      when Array then list(value, shape.first, top)
      end
    end

    def structure(value, kind, shape)
      return value if value.is_a?(kind)

      raise ArgumentError, "the shape #{shape.class} meets a #{value.class}"
    end

    # A :scalar transform sees only scalars; a :hash transform only a Hash.
    def transform_input(name, value)
      takes = McpAllowlist.configuration.transform_for(name).takes
      return value if takes == :hash && value.is_a?(Hash)
      return value if takes == :scalar && self.class.scalar?(value)

      raise ArgumentError, "transform #{name.inspect} takes a #{takes}, not a #{value.class}"
    end

    # A :scalar transform answers a scalar or nil. A :hash transform answers nil or a Hash
    # whose keys are among its declared `returns` and whose values are scalars or nil, so a
    # copy of its input, which would carry keys no shape names, raises.
    def check_output(name, returns, output)
      return if output.nil?
      return if returns.nil? && self.class.scalar?(output)
      return if returns && output.is_a?(Hash) && (output.keys - returns).empty? &&
                output.each_value.all? { |inner| inner.nil? || self.class.scalar?(inner) }

      raise ArgumentError, "transform #{name.inspect} answered a value outside its declared output"
    end

    def next_result(name)
      index = @cursor[name]
      @cursor[name] += 1
      @results.fetch(name).fetch(index)
    end

    def scalar(value)
      return value if self.class.scalar?(value)

      raise ArgumentError, "a :keep shape holds a #{value.class}; name its keys instead"
    end

    def list(value, inner, top)
      items = value.map { |item| project(item, inner) }
      return items if top || !items.all? { |item| item.is_a?(Hash) && item.key?(:id) }

      items.sort_by { |item| item[:id].to_i }
    end
  end
end

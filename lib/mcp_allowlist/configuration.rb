module McpAllowlist
  # What the host application supplies: its sentences, its error reporter, its logger, the
  # exceptions that mean "not found", and the transforms its shapes name.
  class Configuration
    DEFAULT_MESSAGES = {
      not_found: "Not found.",
      failed: "The request could not be completed.",
      bad_request: "Bad request."
    }.freeze

    # What a transform takes: :scalar (one of Projection::SCALARS) or :hash (a Hash, from which
    # the transform builds its own output).
    TRANSFORM_INPUTS = %i[scalar hash].freeze

    # A registered transform: the callable, the kind of value it takes, and for a :hash
    # transform the keys its output Hash may hold.
    Transform = Data.define(:callable, :takes, :returns)

    # message: ->(key, **options) { String }, the sentence a refusal answers.
    # error_reporter: ->(error, tool_name) { }, called for an unexpected exception; tool_name is
    #   nil when the exception was raised outside a tool.
    attr_accessor :message, :error_reporter, :logger, :not_found_errors

    def initialize
      @message = ->(key, **options) { format(DEFAULT_MESSAGES.fetch(key), **options) }
      @error_reporter = ->(_error, _tool_name) { }
      @logger = Logger.new(nil)
      @not_found_errors = []
      @transforms = {}
      transform(:scrub) { |values| values.map { |value| scrub(value) } }
    end

    # A transform takes every value of one projection that its name marks, in order, and
    # returns their replacements in the same order, so it can load what it needs in one query.
    # The projection checks each value against `takes` before the transform sees it, so a
    # :scalar transform never turns a Hash or an Array into text that carries unnamed keys.
    # A :hash transform declares in `returns` the keys of the Hash it answers; an answer with
    # any other key, or with a value that is not a scalar, raises, so a copy of the input can
    # never leave.
    def transform(name, callable = nil, takes: :scalar, returns: nil, &block)
      raise ArgumentError, "takes must be one of #{TRANSFORM_INPUTS.inspect}" unless TRANSFORM_INPUTS.include?(takes)
      raise ArgumentError, "a :hash transform needs returns: [keys]" if takes == :hash && Array(returns).empty?
      raise ArgumentError, "returns: applies only to a :hash transform" if takes == :scalar && returns

      @transforms[name.to_sym] = Transform.new(callable: callable || block, takes: takes,
                                               returns: returns && returns.map(&:to_sym).freeze)
    end

    def transform_for(name)
      @transforms.fetch(name) { raise ArgumentError, "no transform named #{name.inspect}" }
    end

    private

    # The built-in transform checks its input itself as well, so it stays safe when it is
    # called outside a projection.
    def scrub(value)
      return nil if value.nil?
      raise ArgumentError, "scrub takes a scalar, not a #{value.class}" unless Projection.scalar?(value)

      PiiScrubRu.scrub(value.to_s)
    end
  end
end

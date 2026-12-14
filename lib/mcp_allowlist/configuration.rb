module McpAllowlist
  # What the host application supplies: its sentences, its error reporter, its logger, the
  # exceptions that mean "not found", and the transforms its shapes name.
  class Configuration
    DEFAULT_MESSAGES = {
      not_found: "Not found.",
      failed: "The request could not be completed.",
      bad_request: "Bad request."
    }.freeze

    # message: ->(key, **options) { String }, the sentence a refusal answers.
    # error_reporter: ->(error, tool_name) { }, called for an unexpected exception.
    attr_accessor :message, :error_reporter, :logger, :not_found_errors

    def initialize
      @message = ->(key, **options) { format(DEFAULT_MESSAGES.fetch(key), **options) }
      @error_reporter = ->(_error, _tool_name) { }
      @logger = Logger.new(nil)
      @not_found_errors = []
      @transforms = { scrub: ->(values) { values.map { |value| PiiScrubRu.scrub(value.to_s) } } }
    end

    # A transform takes every value of one projection that its name marks, in order, and
    # returns their replacements in the same order, so it can load what it needs in one query.
    def transform(name, callable = nil, &block)
      @transforms[name.to_sym] = callable || block
    end

    def transform_for(name)
      @transforms.fetch(name) { raise ArgumentError, "no transform named #{name.inspect}" }
    end
  end
end

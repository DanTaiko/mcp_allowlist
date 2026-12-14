module McpAllowlist
  # A tool answer that went through a projection. `Tool#run` sends only this; any other value
  # a tool returns is reported and answers the failure sentence. Only the projection helpers of
  # `Tool` build one (`new` is private), so a tool cannot wrap a raw Hash by mistake.
  class Projected
    # Meta beside the rows: scalar values, or one level of Hash whose values are scalars. Meta
    # is for counts, ids, dates, flags and paging values, never text: it passes no shape and no
    # scrub, so a tool that puts text here sends it as it is.
    def self.check_meta(meta)
      meta.each do |key, value|
        next if meta_scalar?(value)
        next if value.is_a?(Hash) && value.each_value.all? { |inner| meta_scalar?(inner) }

        raise ArgumentError, "meta #{key.inspect} holds a #{value.class}; only scalars and one level of scalar Hash may leave"
      end
      meta
    end

    def self.meta_scalar?(value) = value.nil? || Projection.scalar?(value)

    private_class_method :new

    attr_reader :payload

    def initialize(payload)
      @payload = payload.freeze
    end

    def to_json(*) = payload.to_json(*)
  end
end

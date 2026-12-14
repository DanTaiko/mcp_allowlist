module McpAllowlist
  # Every tool of an application, and the ones one caller may use. A tool left out of a
  # caller's list does not exist for that request: calling it answers "tool not found".
  class Registry
    attr_reader :tools

    def initialize(tools)
      @tools = tools.freeze
      names = tools.map(&:tool_name)
      raise ArgumentError, "duplicate tool names: #{names.tally.select { |_, count| count > 1 }.keys}" if names.uniq.size != names.size
    end

    def for(caller) = tools.select { |tool| tool.allowed?(caller) }
  end
end

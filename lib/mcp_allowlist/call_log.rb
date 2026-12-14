module McpAllowlist
  # One log line per tool call. It names the declared arguments and counts the others, and
  # never writes a value or an undeclared name: both are text the language model chose, and
  # logs usually leave the server.
  module CallLog
    def self.write(tool:, caller_id:, declared:, undeclared_count:, rows:, outcome:, started_at:)
      milliseconds = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round
      McpAllowlist.configuration.logger.info(
        "MCP tool=#{tool} caller=#{caller_id} args=#{declared.sort.join(",")} undeclared=#{undeclared_count} " \
        "rows=#{rows} outcome=#{outcome} ms=#{milliseconds}"
      )
    end
  end
end

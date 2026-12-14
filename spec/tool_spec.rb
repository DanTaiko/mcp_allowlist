require "spec_helper"

RSpec.describe McpAllowlist::Tool do
  let(:caller) { SpecCaller.new(7, [ "reports_view" ]) }
  let(:log) { StringIO.new }

  before do
    McpAllowlist.configure do |config|
      config.logger = Logger.new(log)
      config.message = ->(key, **) { "msg:#{key}" }
      config.not_found_errors = [ KeyError ]
    end
  end

  def make_tool(&body)
    Class.new(described_class) do
      read_only_tool "spec_tool", title: "Spec", description: "A tool for the specs."
      gate "reports_view"
      arguments({ id: { type: "integer" }, page: { type: "integer" }, per: { type: "integer" } })
      define_method(:perform, &body)
    end
  end

  def run(tool, **arguments) = tool.call(server_context: { caller: caller }, **arguments)
  def text(response) = response.content.first[:text]

  it "answers the tool's payload as JSON" do
    response = run(make_tool { { value: params[:id] } }, id: 5)

    expect(response.error?).to be(false)
    expect(JSON.parse(text(response))).to eq("value" => "5")
  end

  it "keeps only declared arguments" do
    response = run(make_tool { { keys: params.keys.sort } }, id: 1, secret: "x")

    expect(JSON.parse(text(response))).to eq("keys" => %w[id per])
  end

  it "answers the refusal sentence for refuse!" do
    response = run(make_tool { refuse!(:bad_request) })

    expect([ response.error?, text(response) ]).to eq([ true, "msg:bad_request" ])
  end

  it "answers not found for the configured not-found errors and for not_found!" do
    expect(text(run(make_tool { {}.fetch(:x) }))).to eq("msg:not_found")
    expect(text(run(make_tool { not_found! }))).to eq("msg:not_found")
  end

  it "reports any other error and never sends its message" do
    reported = []
    McpAllowlist.configuration.error_reporter = ->(error, name) { reported << [ error.message, name ] }
    response = run(make_tool { raise "secret Markerov" })

    expect(text(response)).to eq("msg:failed")
    expect(reported).to eq([ [ "secret Markerov", "spec_tool" ] ])
  end

  it "refuses an id that is not a whole number" do
    expect(text(run(make_tool { { id: id_argument! } }, id: "1; drop"))).to eq("msg:bad_request")
  end

  it "logs declared argument names and only a count of the others" do
    run(make_tool { {} }, id: 3, "Markerov" => "Zinovy")

    expect(log.string).to include("tool=spec_tool caller=7 args=id undeclared=1 rows=0 outcome=ok")
    expect(log.string).not_to include("Markerov")
    expect(log.string).not_to include("Zinovy")
  end

  it "gates by any one of its keys" do
    tool = make_tool { {} }

    expect(tool.allowed?(caller)).to be(true)
    expect(tool.allowed?(SpecCaller.new(8, []))).to be(false)
  end

  it "returns a page of a relation in id order" do
    relation = Struct.new(:rows) do
      def reorder(_) = self
      def offset(count) = self.class.new(rows.sort.drop(count))
      def limit(count) = rows.first(count)
    end
    tool = make_tool do
      rows, meta = id_page(relation.new([ 5, 1, 3 ]), total: 3)
      { rows: rows, meta: meta }
    end

    expect(JSON.parse(text(run(tool, page: 2, per: 10)))).to eq(
      "rows" => [], "meta" => { "page" => 2, "per" => 10, "total" => 3, "total_pages" => 1 }
    )
  end
end

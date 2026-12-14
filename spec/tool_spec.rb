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
      define_method(:perform, &body) if body
    end
  end

  def reporting
    reported = []
    McpAllowlist.configuration.fault_handler = ->(error, name) { reported << [ error.class, name ] }
    reported
  end

  def run(tool, **arguments) = tool.call(server_context: { caller: caller }, **arguments)
  def text(response) = response.content.first[:text]

  it "answers the projected payload as JSON" do
    response = run(make_tool { record({ value: params[:id], hidden: "h" }, { value: :keep }) }, id: 5)

    expect(response.error?).to be(false)
    expect(JSON.parse(text(response))).to eq("data" => { "value" => "5" })
  end

  it "keeps only declared arguments" do
    response = run(make_tool { record({ keys: params.keys.sort }, { keys: [ :keep ] }) }, id: 1, secret: "x")

    expect(JSON.parse(text(response))).to eq("data" => { "keys" => %w[id per] })
  end

  it "projects a list of hashes the tool built itself, with its meta" do
    tool = make_tool { list([ { id: 2, name: "b", note: "n" }, { id: 1, name: "a" } ], { id: :keep, name: :keep }, period: { id: 4, open: true }) }

    expect(JSON.parse(text(run(tool)))).to eq(
      "data" => [ { "id" => 2, "name" => "b" }, { "id" => 1, "name" => "a" } ],
      "meta" => { "total" => 2, "period" => { "id" => 4, "open" => true } }
    )
  end

  it "reports a payload that did not pass a projection and sends none of it" do
    reported = reporting
    response = run(make_tool { { secret: "Markerov" } })

    expect([ response.error?, text(response) ]).to eq([ true, "msg:failed" ])
    expect(reported).to eq([ [ McpAllowlist::Tool::Unprojected, "spec_tool" ] ])
  end

  it "reports meta deeper than one level of scalars" do
    reported = reporting
    nested = make_tool { list([], {}, period: { owner: { name: "Markerov" } }) }
    listed = make_tool { list([], {}, names: [ "Markerov" ]) }

    expect([ text(run(nested)), text(run(listed)) ]).to eq(%w[msg:failed msg:failed])
    expect(reported.map(&:first)).to eq([ ArgumentError, ArgumentError ])
  end

  it "does not let a tool build a projected value itself" do
    expect { McpAllowlist::Projected.new({ data: 1 }) }.to raise_error(NoMethodError)
  end

  it "reports a tool without perform as failed" do
    reported = reporting
    response = run(make_tool)

    expect(text(response)).to eq("msg:failed")
    expect(reported).to eq([ [ McpAllowlist::Tool::PerformMissing, "spec_tool" ] ])
    expect(log.string).to include("outcome=failed")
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
    McpAllowlist.configuration.fault_handler = ->(error, name) { reported << [ error.message, name ] }
    response = run(make_tool { raise "secret Markerov" })

    expect(text(response)).to eq("msg:failed")
    expect(reported).to eq([ [ "secret Markerov", "spec_tool" ] ])
  end

  it "refuses an id that is not a whole number" do
    expect(text(run(make_tool { { id: id_argument! } }, id: "1; drop"))).to eq("msg:bad_request")
  end

  it "logs declared argument names and only a count of the others" do
    run(make_tool { list([], {}) }, id: 3, "Markerov" => "Zinovy")

    expect(log.string).to include("tool=spec_tool caller=7 args=id undeclared=1 rows=0 outcome=ok")
    expect(log.string).not_to include("Markerov")
    expect(log.string).not_to include("Zinovy")
  end

  it "gates by any one of its keys" do
    tool = make_tool { list([], {}) }

    expect(tool.allowed?(caller)).to be(true)
    expect(tool.allowed?(SpecCaller.new(8, []))).to be(false)
  end

  it "refuses a gate without keys or with a blank key, which would open the tool to everyone" do
    expect { Class.new(described_class) { gate } }.to raise_error(ArgumentError)
    expect { Class.new(described_class) { gate([]) } }.to raise_error(ArgumentError)
    expect { Class.new(described_class) { gate("reports_view", "") } }.to raise_error(ArgumentError)
    expect { Class.new(described_class) { gate(nil) } }.to raise_error(ArgumentError)
    expect { Class.new(described_class) { gate(" ") } }.to raise_error(ArgumentError)
  end

  it "returns a page of a relation in id order" do
    relation = Struct.new(:rows) do
      def reorder(_) = self
      def offset(count) = self.class.new(rows.sort.drop(count))
      def limit(count) = rows.first(count)
    end
    tool = make_tool do
      rows, meta = id_page(relation.new([ 5, 1, 3 ]), total: 3)
      list(rows, :keep, **meta)
    end

    expect(JSON.parse(text(run(tool, page: 1, per: 10)))).to eq(
      "data" => [ 1, 3, 5 ], "meta" => { "page" => 1, "per" => 10, "total" => 3, "total_pages" => 1 }
    )
    expect(JSON.parse(text(run(tool, page: 2, per: 10)))).to eq(
      "data" => [], "meta" => { "page" => 2, "per" => 10, "total" => 3, "total_pages" => 1 }
    )
  end

  it "clamps the page to the schema's maximum" do
    relation = Struct.new(:offsets) do
      def reorder(_) = self
      def offset(count) = tap { offsets << count }
      def limit(_) = []
    end.new([])
    tool = make_tool do
      rows, meta = id_page(relation, total: 0)
      list(rows, :keep, **meta)
    end

    expect(JSON.parse(text(run(tool, page: 10**40, per: 10))).dig("meta", "page")).to eq(described_class::MAX_PAGE)
    expect(relation.offsets).to eq([ (described_class::MAX_PAGE - 1) * 10 ])
    expect(described_class::PAGE_PROPERTIES.dig(:page, :maximum)).to eq(described_class::MAX_PAGE)
  end
end

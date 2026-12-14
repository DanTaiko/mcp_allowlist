require "spec_helper"

RSpec.describe McpAllowlist::Projection do
  before do
    PiiScrubRu.configure do |config|
      config.first_name_source = -> { [] }
      config.name_source = ->(_) { [ PiiScrubRu::NameEntry.surname("Маркеров") ] }
      config.hidden_mask = -> { "[x]" }
    end
  end

  it "keeps only the keys the shape names" do
    expect(described_class.row({ id: 1, name: "a", secret: "s" }, { id: :keep, name: :keep })).to eq(id: 1, name: "a")
  end

  it "scrubs with the built-in transform" do
    expect(described_class.row({ note: "звонок Маркерову" }, { note: :scrub })).to eq(note: "звонок [x]")
  end

  it "runs a registered transform once over every value it marks" do
    calls = []
    McpAllowlist.configuration.transform(:upper) do |values|
      calls << values
      values.map(&:upcase)
    end
    rows = [ { name: "a", items: [ { name: "b" } ] }, { name: "c", items: [] } ]
    shape = { name: :upper, items: [ { name: :upper } ] }

    expect(described_class.rows(rows, shape)).to eq([ { name: "A", items: [ { name: "B" } ] }, { name: "C", items: [] } ])
    expect(calls).to eq([ %w[a b c] ])
  end

  it "sorts a nested list of rows by id and keeps the top list in its own order" do
    rows = [ { id: 9, items: [ { id: 3 }, { id: 1 } ] }, { id: 2, items: [] } ]
    shape = { id: :keep, items: [ { id: :keep } ] }

    expect(described_class.rows(rows, shape).map { |row| row[:id] }).to eq([ 9, 2 ])
    expect(described_class.rows(rows, shape).first[:items]).to eq([ { id: 1 }, { id: 3 } ])
  end

  it "refuses a hash under :keep" do
    expect { described_class.row({ person: { name: "x" } }, { person: :keep }) }.to raise_error(ArgumentError)
  end

  it "refuses an unknown transform name" do
    expect { described_class.row({ name: "x" }, { name: :nope }) }.to raise_error(ArgumentError)
  end

  it "keeps nil" do
    expect(described_class.row({ note: nil }, { note: :scrub })).to eq(note: nil)
  end
end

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

  it "refuses a Hash or an Array under :scrub, so no unnamed key leaves as text" do
    expect { described_class.row({ note: { email: "a@b.c", secret: "S" } }, { note: :scrub }) }.to raise_error(ArgumentError)
    expect { described_class.row({ note: [ "S1", { k: "S2" } ] }, { note: :scrub }) }.to raise_error(ArgumentError)
  end

  it "refuses a non-scalar in the built-in scrub called on its own" do
    scrub = McpAllowlist.configuration.transform_for(:scrub).callable

    expect(scrub.call([ nil ])).to eq([ nil ])
    expect { scrub.call([ { secret: "S" } ]) }.to raise_error(ArgumentError)
  end

  it "refuses a Hash or an Array under any scalar transform before the transform runs" do
    seen = []
    McpAllowlist.configuration.transform(:upper) { |values| seen.concat(values).map(&:to_s) }

    expect { described_class.row({ name: { secret: "S" } }, { name: :upper }) }.to raise_error(ArgumentError)
    expect(seen).to be_empty
  end

  it "refuses a list shape on a non-list and a row shape on a non-row" do
    expect { described_class.row({ notes: { secret: "S" } }, { notes: [ :scrub ] }) }.to raise_error(ArgumentError)
    expect { described_class.row({ owner: "x" }, { owner: { id: :keep } }) }.to raise_error(ArgumentError)
    expect { described_class.rows({ id: 1 }, { id: :keep }) }.to raise_error(ArgumentError)
  end

  it "gives a Hash to a transform registered as taking one, and sends only what it built" do
    McpAllowlist.configuration.transform(:person, takes: :hash, returns: %i[person_id]) do |people|
      people.map { |person| { person_id: person[:id] } }
    end

    expect(described_class.row({ owner: { id: 3, name: "Markerov" } }, { owner: :person })).to eq(owner: { person_id: 3 })
    expect { described_class.row({ owner: "Markerov" }, { owner: :person }) }.to raise_error(ArgumentError)
  end

  it "refuses a Hash transform answer with a key outside its returns, a copy of the input among them" do
    config = McpAllowlist.configuration
    config.transform(:echo, takes: :hash, returns: %i[id]) { |people| people }
    config.transform(:copy, takes: :hash, returns: %i[id]) { |people| people.map(&:dup) }
    config.transform(:to_h, takes: :hash, returns: %i[id]) { |people| people.map(&:to_h) }
    config.transform(:extra, takes: :hash, returns: %i[id]) { |people| people.map { |person| { id: person[:id], name: person[:name] } } }
    row = { owner: { id: 3, name: "Markerov" } }

    %i[echo copy to_h extra].each do |name|
      expect { described_class.row(row, { owner: name }) }.to raise_error(ArgumentError, /outside its declared output/)
    end
  end

  it "refuses a Hash transform answer that nests a value or is not a Hash" do
    config = McpAllowlist.configuration
    config.transform(:deep, takes: :hash, returns: %i[inner]) { |people| people.map { |person| { inner: person } } }
    config.transform(:text, takes: :hash, returns: %i[id]) { |people| people.map { |person| person[:name] } }
    row = { owner: { id: 3, name: "Markerov" } }

    expect { described_class.row(row, { owner: :deep }) }.to raise_error(ArgumentError)
    expect { described_class.row(row, { owner: :text }) }.to raise_error(ArgumentError)
  end

  it "accepts a Hash transform answer with only some of its declared keys" do
    McpAllowlist.configuration.transform(:company, takes: :hash, returns: %i[id name]) { |rows| rows.map { |row| { id: row[:id] } } }

    expect(described_class.row({ client: { id: 5, inn: "7701" } }, { client: :company })).to eq(client: { id: 5 })
  end

  it "refuses to register a transform without a sound declaration" do
    config = McpAllowlist.configuration

    expect { config.transform(:odd, takes: :array) { |values| values } }.to raise_error(ArgumentError)
    expect { config.transform(:open, takes: :hash) { |values| values } }.to raise_error(ArgumentError)
    expect { config.transform(:open, takes: :hash, returns: []) { |values| values } }.to raise_error(ArgumentError)
    expect { config.transform(:odd, returns: %i[id]) { |values| values } }.to raise_error(ArgumentError)
  end

  it "keeps nil" do
    expect(described_class.row({ note: nil }, { note: :scrub })).to eq(note: nil)
  end
end

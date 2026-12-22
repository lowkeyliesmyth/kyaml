require "./spec_helper"
require "./mutation_helpers_spec"

describe "deleting via sequence indices" do
  it "removes a middle element and keeps the surviving comments in order" do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        80, # http
        53, # dns
        443, # https
      ]
      YAML

    original = doc.comments
    original.map(&.text).should eq([" http", " dns", " https"])

    doc.delete({"ports", 1}).should be_true

    doc.root.should eq(KYAML.parse("{ports: [80, 443]}"))
    doc.comments.should eq([original[0], original[2]])

    expected = <<-KYAML
      ---
      {
        ports: [
          80, # http
          443, # https
        ],
      }
      KYAML

    doc.to_kyaml.should eq(expected + "\n")
  end

  it "deletes a literal key below a sequence root and returns false on no-ops" do
    doc = KYAML.parse_doc(%([{ports: [{name: web, "0": old, port: 80}]}]))
    path = {0, "ports", 0, "0"}

    doc.delete(path).should be_true
    doc.root.should eq(KYAML.parse("[{ports: [{name: web, port: 80}]}]"))
    doc.root[0]["ports"][0].as_h.keys.should eq(["name", "port"])

    before = mutation_snapshot(doc)

    doc.delete(path).should be_false
    mutation_snapshot(doc).should eq(before)
  end

  it "rejects invalid terminal indices as no-ops" do
    doc = KYAML.parse_doc("ports: [80] # keep\nempty: []\n")
    before = mutation_snapshot(doc)

    [
      {"ports", -1, 1},
      {"ports", 1, 1},
      {"empty", 0, 0},
    ].each do |key, index, length|
      error = expect_raises(KYAML::InvalidSequenceIndexError) do
        doc.delete([key, index])
      end

      error.operation.should eq(KYAML::MutationOperation::Delete)
      error.path.should eq([key, index])
      error.segment_index.should eq(1)
      error.index.should eq(index)
      error.sequence_length.should eq(length)

      mutation_snapshot(doc).should eq(before)
    end
  end
end

describe "sequence comment ownership after deletion" do
  it "removes the first element and keeps a sibling comment that prevents cuddling" do
    doc = KYAML.parse_doc(<<-YAML)
      [
        # obsolete
        {
          port: 80, # old port
        }, # http
        {}, # keep
        [],
      ]
      YAML

    original = doc.comments
    original.map(&.text).should eq([" obsolete", " old port", " http", " keep"])

    doc.delete({0}).should be_true
    doc.root.should eq(KYAML.parse("[{}, []]"))
    doc.comments.should eq([original[3]])

    expected = "---\n[\n  {}, # keep\n  [],\n]\n"
    doc.to_kyaml.should eq(expected)

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(expected)

    reparsed.delete({0}).should be_true
    reparsed.comments.should be_empty
    reparsed.to_kyaml.should eq("---\n[[]]\n")
  end

  it "cuddles the remaining collections after deleting the last commented element" do
    doc = KYAML.parse_doc(<<-YAML)
      [
        {
          port: 443, # secure
        },
        [],
        {}, # obsolete
      ]
      YAML

    original = doc.comments
    original.map(&.text).should eq([" secure", " obsolete"])

    doc.delete({2}).should be_true
    doc.root.should eq(KYAML.parse("[{port: 443}, []]"))
    doc.comments.should eq([original[0]])

    expected = "---\n[{\n  port: 443, # secure\n}, []]\n"
    doc.to_kyaml.should eq(expected)

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(expected)

    reparsed.delete({0, "port"}).should be_true
    reparsed.comments.should be_empty
    reparsed.to_kyaml.should eq("---\n[{}, []]\n")
  end

  it "keeps the empty sequence tail and both enclosing comments after deleting the only element" do
    doc = KYAML.parse_doc(<<-YAML)
      groups: [
        [
          80, # http
          # tail
        ], # group
      ] # groups
      YAML

    original = doc.comments
    original.map(&.text).should eq([" http", " tail", " group", " groups"])

    doc.delete({"groups", 0, 0}).should be_true
    doc.root.should eq(KYAML.parse("{groups: [[]]}"))
    doc.comments.should eq(original[1..])

    expected = <<-KYAML
      ---
      {
        groups: [
          [
            # tail
          ], # group
        ], # groups
      }

      KYAML

    doc.to_kyaml.should eq(expected)

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(expected)

    reparsed.set({"groups", 0}, [443]).should be_true
    reparsed.comments.map(&.text).should eq([" group", " groups"])

    reparsed.delete({"groups", 0}).should be_true
    reparsed.comments.map(&.text).should eq([" groups"])
    reparsed.to_kyaml.should eq("---\n{\n  groups: [], # groups\n}\n")
  end
end

describe "mixed delete path failures" do
  it "checks the root, then editability, then traversal" do
    doc = KYAML.parse_doc("[{}] # outside\n")
    before = mutation_snapshot(doc)

    root = expect_raises(KYAML::ExpectedMappingError) { doc.delete({"0"}) }

    root.segment_index.should be_nil
    root.actual.should eq("sequence")
    mutation_snapshot(doc).should eq(before)

    [{0, "missing"}, {1, "missing"}].each do |path|
      error = expect_raises(KYAML::UnsupportedDocError) { doc.delete(path) }

      error.operation.should eq(KYAML::MutationOperation::Delete)
      error.path.should eq(path.to_a)
      error.reason.should eq(KYAML::UnsupportedDocReason::UnsupportedCommentPlacement)
      error.source_line.should eq(1)
      error.source_column.should eq(6)

      mutation_snapshot(doc).should eq(before)
    end
  end

  it "errors report on path and container mismatches" do
    doc = KYAML.parse_doc("{ports: [{port: 80}]}")
    before = mutation_snapshot(doc)

    root = expect_raises(KYAML::ExpectedSequenceError) { doc.delete({0}) }

    root.segment_index.should be_nil
    root.actual.should eq("mapping")
    mutation_snapshot(doc).should eq(before)

    nested = expect_raises(KYAML::ExpectedSequenceError) do
      doc.delete({"ports", 0, 0})
    end

    nested.path.should eq(["ports", 0, 0])
    nested.segment_index.should eq(1)
    nested.actual.should eq("mapping")
    mutation_snapshot(doc).should eq(before)

    scalar = expect_raises(KYAML::ExpectedMappingError) do
      doc.delete({"ports", 0, "port", "name"})
    end

    scalar.segment_index.should eq(2)
    scalar.actual.should contain("scalar")
    mutation_snapshot(doc).should eq(before)
  end

  it "reports a missing intermediate key" do
    doc = KYAML.parse_doc("[{name: web}]")
    before = mutation_snapshot(doc)
    path = [0, "ports", 0]

    error = expect_raises(KYAML::MissingPathError) { doc.delete(path) }
    path.clear

    error.operation.should eq(KYAML::MutationOperation::Delete)
    error.path.should eq([0, "ports", 0])
    error.segment_index.should eq(1)
    error.key.should eq("ports")

    mutation_snapshot(doc).should eq(before)
  end
end

describe "sequence indices across edits" do
  it "index re-resolves to the same position on the current sequence on every edit" do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        80, # http
        443, # https
        53, # dns
      ]
      YAML

    original = doc.comments
    path = {"ports", 0}

    doc.set(path, 8080).should be_true
    doc.root.should eq(KYAML.parse("{ports: [8080, 443, 53]}"))

    doc.delete(path).should be_true
    doc.root.should eq(KYAML.parse("{ports: [443, 53]}"))
    doc.comments.should eq(original[1..])

    doc.set(path, 8443).should be_true

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      {
        ports: [
          8443, # https
          53, # dns
        ],
      }

      KYAML

    doc.delete(path).should be_true
    doc.root.should eq(KYAML.parse("{ports: [53]}"))
    doc.comments.should eq([original[2]])

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      {
        ports: [
          53, # dns
        ],
      }

      KYAML
  end
end

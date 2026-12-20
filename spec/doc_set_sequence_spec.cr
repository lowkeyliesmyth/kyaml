require "./spec_helper"
require "./mutation_helpers_spec"

describe "setting values through sequence indices" do
  it "updates and inserts key literals through a sequence" do
    doc = KYAML.parse_doc("{ports: [{port: 80}]}")

    doc.set({"ports", 0, "port"}, 443).should be_true
    doc.set(["ports", 0, "0"], "literal").should be_true

    doc.root.should eq(KYAML.parse(%({ports: [{port: 443, "0": literal}]})))
    doc.root["ports"][0].as_h.keys.should eq((["port", "0"]))
  end

  it "replaces nested elements from a sequence root without appending to it" do
    doc = KYAML.parse_doc("[[1], 2]")

    doc.set([0, 0], 3).should be_true
    doc.set({1}, {"port" => 80}).should be_true
    doc.set({1, "port"}, 80).should be_false

    doc.root.should eq(KYAML.parse("[[3], {port: 80}]"))
  end

  it "rejects invalid indices before validating the actual placement" do
    doc = KYAML.parse_doc("{ports: [80], empty: []}")
    before = mutation_snapshot(doc)

    [
      {"ports", -1, 1},
      {"ports", 1, 1},
      {"empty", 0, 0},
    ].each do |k, idx, length|
      error = expect_raises(KYAML::InvalidSequenceIndexError) do
        doc.set({k, idx}, UInt64::MAX)
      end

      error.path.should eq([k, idx])
      error.segment_index.should eq(1)
      error.index.should eq(idx)
      error.sequence_length.should eq(length)

      mutation_snapshot(doc).should eq(before)
    end
  end

  it "keeps the original mapping order and comments for an equal element no-op" do
    doc = KYAML.parse_doc(<<-YAML)
      - name: web # identity
        port: 80 # service
      YAML

    before = mutation_snapshot(doc)

    # All these minor differences should get normalized into an equal no-op
    doc.set({0}, {:port => 80_u16, :name => "web"}).should be_false

    doc.root[0].as_h.keys.should eq(["name", "port"])
    doc.comments.map(&.text).should eq([" identity", " service"])
    mutation_snapshot(doc).should eq(before)
  end

  it "keeps element, sibling, and tail comment type assignment consistent across edits when replacing a subtree" do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        80, # http
        # secure
        {
          port: 443, # old
        }, # https
        53, # dns
        # tail
      ]
      YAML

    path = {"ports", 1}
    orig = doc.comments
    before = doc.to_kyaml

    orig.map(&.text).should eq([
      " http",
      " secure",
      " old",
      " https",
      " dns",
      " tail",
    ])

    doc.set({"ports", 1, "port"}, 444).should be_true
    doc.comments.should eq(orig)
    doc.to_kyaml.should eq(before.sub("443", "444"))

    doc.set(path, 8443).should be_true

    expected = <<-KYAML
      ---
      {
        ports: [
          80, # http
          # secure
          8443, # https
          53, # dns
          # tail
        ],
      }

      KYAML

    doc.to_kyaml.should eq(expected)
    KYAML.emit_doc(doc).should eq(expected)
    doc.comments.should eq(orig.reject { |comment| comment.text == " old" })

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)

    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(expected)
    reparsed.set(path, 9443).should be_true
    reparsed.to_kyaml.should eq(expected.sub("8443", "9443"))
  end

  it "recomputes cuddling rules and copies a replacement mapping in caller order" do
    doc = KYAML.parse_doc("[0, []]")
    replacement = {"target" => 9443, "port" => 8443}

    doc.set([0], replacement).should be_true
    replacement.clear

    doc.root[0].as_h.keys.should eq(["target", "port"])

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      [{
        target: 9443,
        port: 8443,
      }, []]

      KYAML

    doc.set([0], 0).should be_true

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      [
        0,
        [],
      ]

      KYAML
  end
end

describe "mixed set path failures" do
  it "run validation in order: path then root segment then doc editability and then index bounds" do
    # `#set` stops at the first validation failure, so consistent validation order determines which error is presented to callers.
    doc = KYAML.parse_doc("[80] # outside\n")

    [doc, doc.clone].each do |candidate|
      before = mutation_snapshot(candidate)

      expect_raises(KYAML::InvalidPathError) do
        candidate.set([] of Int32, 0)
      end

      root = expect_raises(KYAML::ExpectedMappingError) do
        candidate.set({"0"}, 0)
      end

      root.segment_index.should be_nil
      root.actual.should eq("sequence")

      error = expect_raises(KYAML::UnsupportedDocError) do
        candidate.set({9, "port"}, UInt64::MAX)
      end

      error.path.should eq([9, "port"])
      error.reason.should eq(KYAML::UnsupportedDocReason::UnsupportedCommentPlacement)
      error.source_line.should eq(1)
      error.source_column.should eq(6)

      mutation_snapshot(candidate).should eq(before)
    end
  end

  it "identifies the root or segment that selected the wrong container" do
    doc = KYAML.parse_doc("{ports: [{port: 80}]}")
    before = mutation_snapshot(doc)

    root = expect_raises(KYAML::ExpectedSequenceError) do
      doc.set({0}, 1)
    end

    root.segment_index.should be_nil
    root.actual.should eq("mapping")

    nested = expect_raises(KYAML::ExpectedSequenceError) do
      doc.set({"ports", 0, 0}, 1)
    end

    nested.path.should eq(["ports", 0, 0])
    nested.segment_index.should eq(1)
    nested.actual.should eq("mapping")

    scalar = expect_raises(KYAML::ExpectedSequenceError) do
      doc.set({"ports", 0, "port", 0}, 1)
    end

    scalar.segment_index.should eq(2)
    scalar.actual.should contain("scalar")

    key = expect_raises(KYAML::ExpectedMappingError) do
      doc.set({"ports", "0"}, 1)
    end

    key.segment_index.should eq(0)
    key.actual.should eq("sequence")

    mutation_snapshot(doc).should eq(before)
  end

  it "rejects a missing intermediate key without creating it" do
    doc = KYAML.parse_doc("[{name: web}]")
    before = mutation_snapshot(doc)

    error = expect_raises(KYAML::MissingPathError) do
      doc.set({0, "ports", 0}, UInt64::MAX)
    end

    error.path.should eq([0, "ports", 0])
    error.segment_index.should eq(1)
    error.key.should eq("ports")

    mutation_snapshot(doc).should eq(before)
  end

  it "preserves an empty sequence tail when an op is invalid due to an invalid intermediate index" do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        # reserved
      ]
      YAML

    before = mutation_snapshot(doc)

    error = expect_raises(KYAML::InvalidSequenceIndexError) do
      doc.set({"ports", 0, "name"}, "web")
    end

    error.path.should eq(["ports", 0, "name"])
    error.segment_index.should eq(1)
    error.index.should eq(0)
    error.sequence_length.should eq(0)

    mutation_snapshot(doc).should eq(before)
  end

  it "report an invalid replacement value without changing the doc or misattributing the error cause." do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        {name: web, port: 80}, # public
        # tail
      ]
      YAML

    before = mutation_snapshot(doc)
    path = ["ports", 0]

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(path, {"limits" => [1_u64, UInt64::MAX]})
    end

    path.clear

    error.operation.should eq(KYAML::MutationOperation::Set)
    error.path.should eq(["ports", 0])
    error.value_path.should eq(["limits", 1])
    error.cause.should be_a(OverflowError)

    doc.root["ports"][0].as_h.keys.should eq(["name", "port"])
    mutation_snapshot(doc).should eq(before)
  end
end

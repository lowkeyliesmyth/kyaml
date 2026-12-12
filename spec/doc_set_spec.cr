require "./spec_helper"

private def set_snapshot(doc : KYAML::Doc)
  {doc.root, doc.comments, doc.to_kyaml, doc.clone.to_kyaml}
end

describe "KYAML::Doc#set with scalar values" do
  it "appends keys while preserving replacement order and compares normalized values" do
    doc = KYAML.parse_doc("{head: 1, spec: {}, tail: 3}")

    doc.set({"spec", "foo"}, :ready).should be_true
    doc.set({"spec", "Foo"}, 'x').should be_true
    doc.root["spec"].as_h.keys.should eq(["foo", "Foo"])
    doc.root["spec"]["Foo"].as_s.should eq("x")

    before = set_snapshot(doc)
    doc.set({"spec", "foo"}, "ready").should be_false
    set_snapshot(doc).should eq(before)

    doc.set({"spec", "a/b/c"}, 1.25_f32).should be_true
    doc.root["spec"]["a/b/c"].as_f.should eq(1.25)
    doc.set(["spec"], false).should be_true
    doc.set([""], nil).should be_true
    doc.set(["tail"], 4_u8).should be_true

    doc.root.as_h.keys.should eq(["head", "spec", "tail", ""])
    doc.root["spec"].as_bool.should be_false
    doc.root[""].raw.should be_nil
    doc.root["tail"].as_i.should eq(4)
    KYAML.parse(doc.to_kyaml).should eq(doc.root)
  end

  it "reports the failing parent before inspecting the proposed value" do
    doc = KYAML.parse_doc("spec: {items: [], name: app} # keep\n")
    before = set_snapshot(doc)

    missing = expect_raises(KYAML::MissingPathError) do
      doc.set({"spec", "labels", "app"}, UInt64::MAX)
    end
    missing.operation.should eq(KYAML::MutationOperation::Set)
    missing.path.should eq(["spec", "labels", "app"])
    missing.segment_index.should eq(1)
    missing.key.should eq("labels")

    sequence = expect_raises(KYAML::ExpectedMappingError) do
      doc.set({"spec", "items", "0"}, UInt64::MAX)
    end
    sequence.segment_index.should eq(1)
    sequence.actual.downcase.should contain("sequence")

    scalar = expect_raises(KYAML::ExpectedMappingError) do
      doc.set({"spec", "name", "first"}, UInt64::MAX)
    end
    scalar.segment_index.should eq(1)
    scalar.actual.downcase.should contain("scalar")

    set_snapshot(doc).should eq(before)
  end

  it "checks an empty path and a non-mapping root before rejecting editability" do
    doc = KYAML::Doc.new(KYAML.parse("[]"), [KYAML::Comment.new(" note", 4, 2)])
    before = set_snapshot(doc)

    empty = expect_raises(KYAML::InvalidPathError) do
      doc.set(Array(String).new, UInt64::MAX)
    end
    empty.path.should be_empty

    root = expect_raises(KYAML::ExpectedMappingError) do
      doc.set(["name"], UInt64::MAX)
    end
    root.operation.should eq(KYAML::MutationOperation::Set)
    root.segment_index.should be_nil
    root.actual.downcase.should contain("sequence")

    set_snapshot(doc).should eq(before)
  end

  it "reports all three stored diagnostics on the original and its clone before traversal" do
    examples = [
      {
        KYAML::Doc.new(KYAML.parse("{}"), [KYAML::Comment.new(" note", 4, 2)]),
        KYAML::UnsupportedDocReason::MissingCommentSource, 4, 2,
      },
      {
        KYAML.parse_doc("x: 1 # lost\nx: 2\n"),
        KYAML::UnsupportedDocReason::AmbiguousCommentOwner, 1, 6,
      },
      {
        KYAML.parse_doc("items: [\n  # misplaced\n]\n"),
        KYAML::UnsupportedDocReason::UnsupportedCommentPlacement, 2, 3,
      },
    ]

    examples.each do |doc, reason, line, column|
      [doc, doc.clone].each do |candidate|
        before = set_snapshot(candidate)
        error = expect_raises(KYAML::UnsupportedDocError) do
          candidate.set({"missing", "child"}, UInt64::MAX)
        end

        error.operation.should eq(KYAML::MutationOperation::Set)
        error.path.should eq(["missing", "child"])
        error.reason.should eq(reason)
        error.source_line.should eq(line)
        error.source_column.should eq(column)
        set_snapshot(candidate).should eq(before)
      end
    end
  end

  it "rejects invalid scalars before inserting or replacing an entry" do
    doc = KYAML.parse_doc("value: 1 # keep")
    before = set_snapshot(doc)

    overflow = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(["value"], UInt64::MAX)
    end
    overflow.operation.should eq(KYAML::MutationOperation::Set)
    overflow.path.should eq(["value"])
    overflow.value_path.should be_empty
    overflow.cause.should be_a(OverflowError)

    [Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |val|
      error = expect_raises(KYAML::InvalidMutationValueError) { doc.set(["new"], val) }
      error.value_path.should be_empty
      error.cause.should be_a(KYAML::EmitError)
    end

    malformed = String.new(Bytes[0xff_u8])
    error = expect_raises(KYAML::InvalidMutationValueError) { doc.set(["value"], malformed) }
    error.value_path.should be_empty

    set_snapshot(doc).should eq(before)
  end
end

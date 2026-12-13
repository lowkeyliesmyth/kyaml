require "./spec_helper"

private def set_snapshot(doc : KYAML::Doc)
  {doc.root, doc.comments, doc.to_kyaml, doc.clone.to_kyaml}
end

private class BrokenSetKey
  def initialize(@failure : Exception)
  end

  def to_s : String
    raise @failure
  end
end

describe "KYAML::Doc#set against scalar values" do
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

describe "KYAML::Doc#set against collection values" do
  it "copies nested collections independently when inserting shared inputs" do
    doc = KYAML.parse_doc(<<-YAML)
      {
        spec: {},
        tail: 0
      }
      YAML
    shared = {"count" => 1}
    input = {:left => shared, :right => shared}

    doc.set({"spec", "config"}, input).should be_true

    shared["count"] = 9
    input.clear

    config = doc.root["spec"]["config"]
    config.as_h.keys.should eq(["left", "right"])
    config["left"]["count"].as_i.should eq(1)
    config["right"]["count"].as_i.should eq(1)

    doc.set({"spec", "config", "left", "count"}, 2).should be_true

    doc.root["spec"]["config"]["left"]["count"].as_i.should eq(2)
    doc.root["spec"]["config"]["right"]["count"].as_i.should eq(1)
    KYAML.parse(doc.to_kyaml).should eq(doc.root)
  end

  it "isolates replacement values from subsequent changes to a KYAML::Any input" do
    doc = KYAML.parse_doc(<<-YAML)
      {
        head: 1,
        spec: {},
        tail: 3
      }
      YAML
    replacement = KYAML.parse("{ports: [80, 443]}")
    doc.set(["spec"], replacement).should be_true

    replacement["ports"].as_a.clear
    replacement.as_h.clear

    doc.root.as_h.keys.should eq(["head", "spec", "tail"])
    doc.root["spec"]["ports"].as_a.map(&.as_i).should eq([80, 443])
    KYAML.parse(doc.to_kyaml).should eq(doc.root)
  end

  it "retains the original mapping order for an equal replacement" do
    doc = KYAML.parse_doc(<<-YAML)
      {
        a: 0,
        config: {
          b: [2],
          a: [1]
        },
        z: 3,
      }
      YAML
    before = set_snapshot(doc)
    doc.set(["config"], {"a" => [1], "b" => [2]}).should be_false

    doc.root["config"].as_h.keys.should eq(["b", "a"])
    set_snapshot(doc).should eq(before)
  end

  it "uses the provided mapping order for an unequal replacement" do
    doc = KYAML.parse_doc(<<-YAML)
      {
        a: 0,
        config: {
          b: [2],
          a: [1]
        },
        z: 3,
      }
      YAML

    doc.set(["config"], {"a" => [1], "b" => [3]}).should be_true

    doc.root.as_h.keys.should eq(["a", "config", "z"])
    doc.root["config"]["b"][0].should eq(3)
  end

  it "treats sequence order as significant" do
    doc = KYAML.parse_doc("{ports: [80, 443]}")

    doc.set(["ports"], [80, 443]).should be_false
    doc.set(["ports"], [443, 80]).should be_true

    doc.root["ports"].as_a.map(&.as_i).should eq([443, 80])
  end

  it "accepts empty collections and empty normalized mapping keys" do
    doc = KYAML.parse_doc("{}")

    doc.set(["items"], Array(String).new).should be_true
    doc.set(["config"], Hash(String, Int32).new).should be_true
    doc.set(["labels"], {"" => :ready}).should be_true

    doc.root["items"].as_a.should be_empty
    doc.root["config"].as_h.should be_empty
    doc.root["labels"][""].as_s.should eq("ready")
    KYAML.parse(doc.to_kyaml).should eq(doc.root)
  end
end

describe "KYAML::Doc#set recursive value validation" do
  it "reports a nested int conversion failure relative to the proposed value" do
    doc = KYAML.parse_doc("spec: {} # keep")
    before = set_snapshot(doc)
    value = {:ports => [80_u64, UInt64::MAX]}

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set({"spec", "service"}, value)
    end

    error.operation.should eq(KYAML::MutationOperation::Set)
    error.path.should eq(["spec", "service"])
    error.value_path.should eq(["ports", 1])
    error.cause.should be_a(OverflowError)
    set_snapshot(doc).should eq(before)
  end

  it "rejects a non-finite float inside a wrapped collection" do
    doc = KYAML.parse_doc("config: 1 # keep")
    before = set_snapshot(doc)
    value = KYAML::Any.new([KYAML::Any.new(Float64::NAN)])

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(["config"], value)
    end

    error.value_path.should eq([0])
    error.cause.should be_a(KYAML::EmitError)
    set_snapshot(doc).should eq(before)
  end

  it "reports the repeated conference in a cycle through an array and a mapping" do
    doc = KYAML.parse_doc("config: 1 # keep")
    before = set_snapshot(doc)
    cycle = [] of KYAML::Any
    cycle << KYAML::Any.new({"back" => KYAML::Any.new(cycle)})

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(["config"], cycle)
    end

    error.value_path.should eq([0, "back"])
    error.cause.should be_nil
    set_snapshot(doc).should eq(before)
  end

  it "rejects a self-containing mapping" do
    doc = KYAML.parse_doc("config: 1 # keep")
    before = set_snapshot(doc)
    cycle = {} of String => KYAML::Any
    cycle["self"] = KYAML::Any.new(cycle)

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(["config"], KYAML::Any.new(cycle))
    end

    error.value_path.should eq(["self"])
    error.cause.should be_nil
    set_snapshot(doc).should eq(before)
  end

  it "identifies the conflicting normalized key inside a sequence" do
    doc = KYAML.parse_doc("config: 1 # keep")
    before = set_snapshot(doc)
    collision = {1 => "old", "1" => "new"}

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(["config"], [collision])
    end

    error.value_path.should eq([0, "1"])
    error.cause.should be_nil
    set_snapshot(doc).should eq(before)
  end

  it "rejects malformed UTF8 in a proposed mapping key" do
    doc = KYAML.parse_doc("config: 1 # keep")
    before = set_snapshot(doc)
    malformed = String.new(Bytes[0xff_u8])

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.set(["config"], {malformed => 1})
    end

    error.value_path.should eq([malformed])
    set_snapshot(doc).should eq(before)
  end

  it "continues normalizing colliding keys during emission" do
    collision = {1 => "old", "1" => "new"}

    emitted = KYAML.emit(collision)

    KYAML.parse(emitted).should eq(KYAML.parse(%({"1": "new"})))
  end

  it "propagates an unexpected key conversion failure unchanged" do
    doc = KYAML.parse_doc("config: 1 # keep")
    before = set_snapshot(doc)
    failure = ArgumentError.new("key conversion failed")
    key = BrokenSetKey.new(failure)

    raised = expect_raises(ArgumentError) do
      doc.set(["config"], {key => 1})
    end

    raised.should be(failure)
    set_snapshot(doc).should eq(before)

    doc.set(["config"], {"valid" => true}).should be_true
    doc.root["config"]["valid"].as_bool.should be_true
  end
end

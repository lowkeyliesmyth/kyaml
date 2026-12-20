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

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
end

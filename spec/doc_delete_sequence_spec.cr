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

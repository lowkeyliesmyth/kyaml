require "./spec_helper"

private def delete_snapshot(doc : KYAML::Doc)
  copy = doc.clone
  {doc.root, doc.comments, doc.to_kyaml, copy.root, copy.comments, copy.to_kyaml}
end

describe "KYAML::Doc#delete" do
  it "removes a root entry and its subtree through every reference while leaving a clone untouched" do
    doc = KYAML.parse_doc(<<-YAML)
      {
        head: 1,
        spec: {
          ports:  [80, 443]
        },
        tail: 3,
      }
      YAML
    same = doc
    copy = doc.clone

    doc.delete(["spec"]).should be_true

    same.root.as_h.keys.should eq(["head", "tail"])
    doc.root.should eq(KYAML.parse("{head: 1, tail: 3}"))
    copy.root.as_h.keys.should eq(["head", "spec", "tail"])
    copy.root["spec"]["ports"].as_a.map(&.as_i).should eq([80, 443])
    KYAML.parse(doc.to_kyaml).should eq(doc.root)
  end

  it "keeps the parent mapping after deleting its only child entry" do
    doc = KYAML.parse_doc("{name: service, meta: {name: web}}")

    doc.delete({"meta", "name"}).should be_true

    doc.root.as_h.keys.should eq(["name", "meta"])
    doc.root["name"].as_s.should eq("service")
    doc.root["meta"].as_h.should be_empty
    KYAML.parse(doc.to_kyaml).should eq(doc.root)

    before = delete_snapshot(doc)

    doc.delete({"meta", "name"}).should be_false
    delete_snapshot(doc).should eq(before)
  end

  it "returns false as a no-op for an missing target root key" do
    doc = KYAML.parse_doc("name: web # keep\ntail: 2\n")
    before = delete_snapshot(doc)

    doc.delete(["Name"]).should be_false

    delete_snapshot(doc).should eq(before)
  end

  it "raises on a missing intermediate parent key in the path instead of treating it like a missing target key" do
    doc = KYAML.parse_doc("{meta: {name: web}}")
    before = delete_snapshot(doc)
    path = ["meta", "labels", "app"]

    error = expect_raises(KYAML::MissingPathError) do
      doc.delete(path)
    end
    path.clear

    error.operation.should eq(KYAML::MutationOperation::Delete)
    error.path.should eq(["meta", "labels", "app"])
    error.segment_index.should eq(1)
    error.key.should eq("labels")
    delete_snapshot(doc).should eq(before)
  end
end

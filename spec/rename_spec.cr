require "./spec_helper"

describe "KYAML::Doc#rename" do
  it "renames a key in place while leaving a clone unchanged" do
    doc = KYAML::Doc.new(
      KYAML.parse("{head: 1, spec: {ports: [80, 443]}, tail: 3}"),
      [] of KYAML::Comment
    )
    same = doc
    copy = doc.clone

    doc.rename(["spec"], "config").should be_true

    same.root.as_h.keys.should eq(["head", "config", "tail"])
    same.root["config"].should eq(copy.root["spec"])
    copy.root.as_h.keys.should eq(["head", "spec", "tail"])
    KYAML.parse(doc.to_kyaml).should eq(doc.root)
  end

  it "supports case sensitive changes and skips an exact match" do
    doc = KYAML.parse_doc("{meta: {name: app, tail: 2}}")

    doc.rename({"meta", "name"}, "Name").should be_true
    before = doc.to_kyaml

    doc.rename({"meta", "Name"}, "Name").should be_false

    doc.root["meta"].as_h.keys.should eq(["Name", "tail"])
    doc.to_kyaml.should eq(before)
  end

  it "a missing key counts as a rejection even if the names match as a no-op" do
    doc = KYAML.parse_doc("{meta: {}}")
    before = doc.to_kyaml

    error = expect_raises(KYAML::MissingPathError) do
      doc.rename({"meta", "name"}, "name")
    end

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["meta", "name"])
    error.segment_index.should eq(1)
    error.key.should eq("name")
    doc.to_kyaml.should eq(before)
  end

  it "rejects an existing target key even if the values match as a no-op" do
    doc = KYAML.parse_doc("{meta: {name: app, alias: app}}")
    before = doc.to_kyaml
    path = ["meta", "name"]

    error = expect_raises(KYAML::RenameConflictError) do
      doc.rename(path, "alias")
    end
    path.clear

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["meta", "name"])
    error.new_key.should eq("alias")
    doc.to_kyaml.should eq(before)

    doc.rename({"meta", "name"}, "title").should be_true
  end
end

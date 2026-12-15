require "./spec_helper"
require "./mutation_helpers_spec"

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

    before = mutation_snapshot(doc)

    doc.delete({"meta", "name"}).should be_false
    mutation_snapshot(doc).should eq(before)
  end

  it "returns false as a no-op for a missing target root key" do
    doc = KYAML.parse_doc("name: web # keep\ntail: 2\n")
    before = mutation_snapshot(doc)

    doc.delete(["Name"]).should be_false

    mutation_snapshot(doc).should eq(before)
  end

  it "raises on a missing intermediate parent key in the path instead of treating it like a missing target key" do
    doc = KYAML.parse_doc("{meta: {name: web}}")
    before = mutation_snapshot(doc)
    path = ["meta", "labels", "app"]

    error = expect_raises(KYAML::MissingPathError) do
      doc.delete(path)
    end
    path.clear

    error.operation.should eq(KYAML::MutationOperation::Delete)
    error.path.should eq(["meta", "labels", "app"])
    error.segment_index.should eq(1)
    error.key.should eq("labels")
    mutation_snapshot(doc).should eq(before)
  end
end

describe "KYAML::Doc#delete validation and failure atomicity" do
  it "rejects an empty path before other checks" do
    doc = KYAML::Doc.new(KYAML.parse("[]"), [KYAML::Comment.new(" note", 4, 2)])
    before = mutation_snapshot(doc)

    error = expect_raises(KYAML::InvalidPathError) do
      doc.delete(Array(String).new)
    end

    error.operation.should eq(KYAML::MutationOperation::Delete)
    error.path.should be_empty
    mutation_snapshot(doc).should eq(before)
  end

  it "validates the root is a mapping first before checking for editability" do
    [{"42", "scalar"}, {"[]", "sequence"}].each do |source, kind|
      root = KYAML.parse(source)
      docs = [
        KYAML::Doc.new(root, [] of KYAML::Comment),
        KYAML::Doc.new(root, [KYAML::Comment.new(" note", 4, 2)]),
      ]

      docs.each do |doc|
        before = mutation_snapshot(doc)

        error = expect_raises(KYAML::ExpectedMappingError) do
          doc.delete(["name"])
        end

        error.operation.should eq(KYAML::MutationOperation::Delete)
        error.path.should eq(["name"])
        error.segment_index.should be_nil
        error.actual.downcase.should contain(kind)
        mutation_snapshot(doc).should eq(before)
      end
    end
  end

  it "rejects early on an uneditable mapping before doing traversal or missing-key verification" do
    doc = KYAML::Doc.new(
      KYAML.parse("{name: web}"),
      [KYAML::Comment.new(" note", 4, 2)]
    )

    [doc, doc.clone].each do |candidate|
      before = mutation_snapshot(candidate)

      [["name"], ["absent"], ["missing", "child"]].each do |path|
        error = expect_raises(KYAML::UnsupportedDocError) do
          candidate.delete(path)
        end

        error.operation.should eq(KYAML::MutationOperation::Delete)
        error.path.should eq(path)
        error.reason.should eq(KYAML::UnsupportedDocReason::MissingCommentSource)
        error.source_line.should eq(4)
        error.source_column.should eq(2)
        mutation_snapshot(candidate).should eq(before)
      end
    end
  end

  it "reports where a scalar or sequence blocks deletion" do
    doc = KYAML.parse_doc(<<-YAML)
      name: web # keep
      spec: {
        ports: [80]
      }
      YAML
    before = mutation_snapshot(doc)

    cases = [
      {["name", "child"], 0, "scalar"},
      {["spec", "ports", "0"], 1, "sequence"},
    ]

    cases.each do |path, index, kind|
      error = expect_raises(KYAML::ExpectedMappingError) do
        doc.delete(path)
      end

      error.operation.should eq(KYAML::MutationOperation::Delete)
      error.path.should eq(path)
      error.segment_index.should eq(index)
      error.actual.downcase.should contain(kind)
      mutation_snapshot(doc).should eq(before)
    end

    doc.delete({"spec", "ports"}).should be_true
    doc.root["spec"].as_h.should be_empty
  end

  it "raises path read errors before traversal and leaves any isolated cloned doc editable" do
    doc = KYAML.parse_doc("name: web # keep\ntail: 2\n")
    before = mutation_snapshot(doc)
    failure = ArgumentError.new("path read failed")

    raised = expect_raises(ArgumentError) do
      doc.delete(FailingMutationPath.new(failure))
    end

    raised.should be(failure)
    mutation_snapshot(doc).should eq(before)

    copy = doc.clone
    copy.delete(["name"]).should be_true
    mutation_snapshot(doc).should eq(before)

    doc.delete(["tail"]).should be_true
    copy.root.as_h.keys.should eq(["tail"])
    doc.root.as_h.keys.should eq(["name"])
  end
end

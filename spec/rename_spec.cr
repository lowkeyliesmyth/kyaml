require "./spec_helper"

private def rename_snapshot(doc : KYAML::Doc)
  copy = doc.clone
  {doc.root, doc.comments, doc.to_kyaml, copy.root, copy.comments, copy.to_kyaml}
end

# Represents a caller-supplied path whose second segment can't be retrieved.
private class FailingRenamePath
  include Indexable(String)

  def initialize(@failure : Exception)
  end

  def size : Int32
    2
  end

  def unsafe_fetch(index : Int) : String
    return "missing" if index == 0

    raise @failure
  end
end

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
    before = rename_snapshot(doc)

    doc.rename({"meta", "Name"}, "Name").should be_false

    doc.root["meta"].as_h.keys.should eq(["Name", "tail"])
    rename_snapshot(doc).should eq(before)
  end

  it "a missing key counts as a rejection even if the names match as a no-op" do
    doc = KYAML.parse_doc("{meta: {}}")
    before = rename_snapshot(doc)

    error = expect_raises(KYAML::MissingPathError) do
      doc.rename({"meta", "name"}, "name")
    end

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["meta", "name"])
    error.segment_index.should eq(1)
    error.key.should eq("name")
    rename_snapshot(doc).should eq(before)
  end

  it "rejects an existing target key even if the values match as a no-op" do
    doc = KYAML.parse_doc("{meta: {name: app, alias: app}}")
    before = rename_snapshot(doc)
    path = ["meta", "name"]

    error = expect_raises(KYAML::RenameConflictError) do
      doc.rename(path, "alias")
    end
    path.clear

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["meta", "name"])
    error.new_key.should eq("alias")
    rename_snapshot(doc).should eq(before)

    doc.rename({"meta", "name"}, "title").should be_true
  end
end

describe "KYAML::Doc#rename validation and failure atomicity" do
  it "rejects an empty path before checking the root or whether the document can be edited" do
    doc = KYAML::Doc.new(KYAML.parse("[]"), [KYAML::Comment.new(" note", 4, 2)])
    before = rename_snapshot(doc)

    error = expect_raises(KYAML::InvalidPathError) do
      doc.rename(Array(String).new, "title")
    end

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should be_empty
    rename_snapshot(doc).should eq(before)
  end

  it "rejects a single value or a list at the root before checking whether the doc can be edited" do
    [{"42", "scalar"}, {"[]", "sequence"}].each do |source, kind|
      root = KYAML.parse(source)
      docs = [
        KYAML::Doc.new(root, [] of KYAML::Comment),
        KYAML::Doc.new(root, [KYAML::Comment.new(" note", 4, 2)]),
      ]

      docs.each do |doc|
        before = rename_snapshot(doc)

        error = expect_raises(KYAML::ExpectedMappingError) do
          doc.rename(["name"], "title")
        end

        error.operation.should eq(KYAML::MutationOperation::Rename)
        error.path.should eq(["name"])
        error.segment_index.should be_nil
        error.actual.downcase.should contain(kind)
        rename_snapshot(doc).should eq(before)
      end
    end
  end

  it "rejects a non-editable mapping edited before looking up the key or accepting a same-key no-op" do
    doc = KYAML::Doc.new(
      KYAML.parse("{name: web}"),
      [KYAML::Comment.new(" note", 4, 2)]
    )

    [doc, doc.clone].each do |candidate|
      [["name"], ["missing", "name"]].each do |path|
        before = rename_snapshot(candidate)

        error = expect_raises(KYAML::UnsupportedDocError) do
          candidate.rename(path, "name")
        end

        error.operation.should eq(KYAML::MutationOperation::Rename)
        error.path.should eq(path)
        error.reason.should eq(KYAML::UnsupportedDocReason::MissingCommentSource)
        error.source_line.should eq(4)
        error.source_column.should eq(2)
        rename_snapshot(candidate).should eq(before)
      end
    end
  end

  it "reports the first missing intermediate key on the mutation path" do
    doc = KYAML.parse_doc("meta: {title: web} # keep\ntail: 2\n")
    before = rename_snapshot(doc)
    path = ["meta", "labels", "name"]

    error = expect_raises(KYAML::MissingPathError) do
      doc.rename(path, "title")
    end
    path.clear

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["meta", "labels", "name"])
    error.segment_index.should eq(1)
    error.key.should eq("labels")
    rename_snapshot(doc).should eq(before)
  end

  it "reports the location of the sequence or scalar that blocks path traversal" do
    doc = KYAML.parse_doc("name: web # keep\nspec: {ports: [80]}\n")
    before = rename_snapshot(doc)

    cases = [
      {["name", "child"], 0, "scalar"},
      {["spec", "ports", "0"], 1, "sequence"},
    ]

    cases.each do |path, index, kind|
      error = expect_raises(KYAML::ExpectedMappingError) do
        doc.rename(path, "title")
      end

      error.operation.should eq(KYAML::MutationOperation::Rename)
      error.path.should eq(path)
      error.segment_index.should eq(index)
      error.actual.downcase.should contain(kind)
      rename_snapshot(doc).should eq(before)
    end
  end

  it "copies the entire path before lookup traversal and propagates read errors" do
    doc = KYAML.parse_doc("name: web # keep\ntail: 2\n")
    before = rename_snapshot(doc)
    failure = ArgumentError.new("path read failed")

    raised = expect_raises(ArgumentError) do
      doc.rename(FailingRenamePath.new(failure), "title")
    end

    raised.should be(failure)
    rename_snapshot(doc).should eq(before)

    copy = doc.clone
    copy.rename(["name"], "label").should be_true
    rename_snapshot(doc).should eq(before)

    doc.rename(["name"], "title").should be_true
    copy.root.as_h.keys.should eq(["label", "tail"])
    doc.root.as_h.keys.should eq(["title", "tail"])
  end
end

describe "KYAML::Doc#rename literal keys and ordering" do
  it "renames a solo-entry key to and from an empty string" do
    doc = KYAML.parse_doc("{name: web}")

    doc.rename(["name"], "").should be_true
    doc.root.as_h.keys.should eq([""])
    KYAML.parse(doc.to_kyaml)[""].as_s.should eq("web")

    before = rename_snapshot(doc)
    doc.rename([""], "").should be_false
    rename_snapshot(doc).should eq(before)

    doc.rename([""], "title").should be_true
    doc.root.as_h.keys.should eq(["title"])
    doc.root["title"].as_s.should eq("web")
  end

  it "rejects renaming existing key edge cases: empty keys and case-distinct keys" do
    doc = KYAML.parse_doc(%({name: web, Name: api, "": other}))
    before = rename_snapshot(doc)

    ["", "Name"].each do |destination|
      error = expect_raises(KYAML::RenameConflictError) do
        doc.rename(["name"], destination)
      end

      error.operation.should eq(KYAML::MutationOperation::Rename)
      error.path.should eq(["name"])
      error.new_key.should eq(destination)
      rename_snapshot(doc).should eq(before)
    end
  end

  it "treats dotted and filesystem-path-looking keys as literal characters" do
    doc = KYAML.parse_doc(%({"a.b": {first: 1, "../config": {ports: [80, 443]}, last: 3}}))
    value = doc.root["a.b"]["../config"]
    current = "../config"

    ["./config", "path/to/config", "config.v2"].each do |destination|
      doc.rename({"a.b", current}, destination).should be_true

      nested = doc.root["a.b"]
      nested.as_h.keys.should eq(["first", destination, "last"])
      nested[destination].should eq(value)
      KYAML.parse(doc.to_kyaml)["a.b"].as_h.keys.should eq(nested.as_h.keys)

      current = destination
    end
  end

  it "keeps entries in order when old key names are reused" do
    doc = KYAML.parse_doc("{first: 1, middle: 2, last: 3}")

    doc.rename(["first"], "head").should be_true
    doc.root.as_h.keys.should eq(["head", "middle", "last"])

    doc.rename(["middle"], "first").should be_true
    doc.root.as_h.keys.should eq(["head", "first", "last"])

    doc.rename(["last"], "middle").should be_true

    result = KYAML.parse(doc.to_kyaml)
    result.as_h.keys.should eq(["head", "first", "middle"])
    result.as_h.values.map(&.as_i).should eq([1, 2, 3])
    result.should eq(doc.root)
  end

  it "fails repeated key renames" do
    doc = KYAML.parse_doc("name: web # keep\ntail: 2\n")
    doc.rename(["name"], "title").should be_true
    before = rename_snapshot(doc)

    error = expect_raises(KYAML::MissingPathError) do
      doc.rename(["name"], "title")
    end

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["name"])
    error.segment_index.should eq(0)
    error.key.should eq("name")
    rename_snapshot(doc).should eq(before)
  end
end

require "./spec_helper"
require "./repeated_key_fixtures_spec"

# Verify that a non-editable doc and its clone retain the same diagnostic info, values, comments, and uneditable output across repeated mutation attempts.
private def check_rejection(doc : KYAML::Doc, reason : KYAML::UnsupportedDocReason, line : Int32, column : Int32, expected : String) : Nil
  root = doc.root
  comments = doc.comments

  [doc, doc.clone].each do |candidate|
    candidate.to_kyaml.should eq(expected)

    2.times do
      error = expect_raises(KYAML::UnsupportedDocError) do
        candidate.set(["probe"], 1)
      end

      error.reason.should eq(reason)
      error.source_line.should eq(line)
      error.source_column.should eq(column)

      candidate.root.should eq(root)
      candidate.comments.should eq(comments)
      KYAML.emit_doc(candidate).should eq(expected)
    end
  end
end

describe "stored document diagnostics" do
  ambiguous = KYAML::UnsupportedDocReason::AmbiguousCommentOwner
  misplaced = KYAML::UnsupportedDocReason::UnsupportedCommentPlacement

  fixtures = File.join(__DIR__, "fixtures", "compatibility", "v0.3.x")

  [
    {"duplicate-commented-key", 1, 13},
    {"duplicate-commented-subtree", 2, 3},
    {"colliding-commented-scalar-keys", 1, 8},
  ].each do |name, line, column|
    it "retains the discarded owner's diagnostic and uneditable bytes for #{name}" do
      source = File.read(File.join(fixtures, "#{name}.input.yaml"))
      expected = repeated_key_output(name)

      check_rejection(KYAML.parse_doc(source), ambiguous, line, column, expected)
    end
  end

  it "rejects a comment inside a discarded scalar-key collision subtree" do
    doc = KYAML.parse_doc("1:\n  child: old # lost\n\"1\": new\n")

    doc.comments.should eq([KYAML::Comment.new(" lost", 2, 14)])

    check_rejection(doc, ambiguous, 2, 14, "---\n{\n  \"1\": \"new\",\n}\n")
  end

  it "keeps a normalized winner editable when the discarded subtree has no comments" do
    doc = KYAML.parse_doc("1:\n  child: old\nkeep: true # other\n\"1\": new # winner\n")

    doc.rename(["1"], "name").should be_true
    doc.set(["name"], "web").should be_true

    doc.comments.should eq([
      KYAML::Comment.new(" winner", 4, 10),
      KYAML::Comment.new(" other", 3, 12),
    ])

    doc.to_kyaml.should eq("---\n{\n  name: \"web\", # winner\n  keep: true, # other\n}\n")
  end

  it "reports unsupported placement after a mapping root" do
    doc = KYAML.parse_doc("{a: 1} # root\n")

    check_rejection(doc, misplaced, 1, 8, "---\n{\n  a: 1,\n}\n")
  end

  it "reports the first problematic comment in source order" do
    prefix = "ok: 1 # kept\n"
    duplicate = "x: 1 # lost\nx: 2\n"
    sequence = "items: [\n  # misplaced\n]\n"

    first = KYAML.parse_doc(prefix + duplicate + sequence)
    second = KYAML.parse_doc(prefix + sequence + duplicate)

    first.comments.map(&.text).should eq([" kept", " lost", " misplaced"])
    second.comments.map(&.text).should eq([" kept", " misplaced", " lost"])

    check_rejection(first, ambiguous, 2, 6, "---\n{\n  ok: 1, # kept\n  x: 2,\n  items: [],\n}\n")
    check_rejection(second, misplaced, 3, 3, "---\n{\n  ok: 1, # kept\n  items: [],\n  x: 2,\n}\n")
  end

  it "keeps the first supplied diagnostic after the caller clears the comments" do
    comments = [
      KYAML::Comment.new(" first", 9, 4),
      KYAML::Comment.new(" second", 2, 1),
    ]

    doc = KYAML::Doc.new(KYAML.parse("{a: 1}"), comments)

    comments.clear

    doc.comments.map(&.text).should eq([" first", " second"])

    check_rejection(doc, KYAML::UnsupportedDocReason::MissingCommentSource, 9, 4, "---\n{\n  a: 1,\n}\n")
  end

  it "isolates editable aliases and merges from a rejected merge in the same stream" do
    docs = KYAML.parse_all_docs(<<-YAML)
      ---
      base: &b
        port: 80 # declaration
      copy: *b # copy
      result: {<<: *b}
      ---
      base: &b {port: 90}
      result:
        <<: *b # removed
      YAML

    docs.size.should eq(2)

    editable, rejected = docs

    uneditable = <<-KYAML
      ---
      {
        base: {
          port: 90,
        },
        result: {
          port: 90,
        },
      }

      KYAML

    editable.set({"copy", "port"}, 81).should be_true

    check_rejection(rejected, ambiguous, 9, 10, uneditable)

    editable.set({"result", "port"}, 82).should be_true

    owned = <<-KYAML
      ---
      {
        base: {
          port: 80, # declaration
        },
        copy: {
          port: 81,
        }, # copy
        result: {
          port: 82,
        },
      }

      KYAML

    KYAML.emit_all_docs(docs).should eq(owned + uneditable)
    KYAML.parse_all_docs(owned + uneditable).map(&.root).should eq(docs.map(&.root))
  end

  it "preserves rejection on a clone but lets a fresh parse edit the winning entry" do
    name = "duplicate-commented-key"
    doc = KYAML.parse_doc(File.read(File.join(fixtures, "#{name}.input.yaml")))
    expected = repeated_key_output(name)

    original = [
      KYAML::Comment.new(" discarded", 1, 13),
      KYAML::Comment.new(" keep", 2, 12),
      KYAML::Comment.new(" winning dupe", 3, 13),
    ]

    copy = doc.clone

    doc.comments.clear
    copy.root.as_h.clear

    [doc, copy].each do |candidate|
      candidate.to_kyaml.should eq(expected)

      error = expect_raises(KYAML::UnsupportedDocError) do
        candidate.rename(["target"], "target")
      end

      error.reason.should eq(ambiguous)
      error.source_line.should eq(1)
      error.source_column.should eq(13)

      candidate.comments.should eq(original)
      candidate.root.as_h.keys.should eq(%w[target keep])
      KYAML.emit_doc(candidate).should eq(expected)
    end

    reparsed = KYAML.parse_doc(doc.to_kyaml)

    reparsed.root.should eq(doc.root)
    reparsed.comments.map(&.text).should eq([" winning dupe", " keep"])

    reparsed.rename(["target"], "target").should be_false
    reparsed.rename(["target"], "service").should be_true

    reparsed.to_kyaml.should eq(expected.sub("target:", "service:"))

    doc.to_kyaml.should eq(expected)
    copy.comments.should eq(original)
  end
end

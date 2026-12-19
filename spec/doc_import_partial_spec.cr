require "./spec_helper"

# Import parsed YAML using the same normalized values, source nodes, and scanned comments provided by the public parser.
private def import_source(text : String) : KYAML::Owned::Tree | KYAML::Importer::Rejected
  KYAML::Importer.import(
    KYAML.parse(text),
    KYAML::CommentScanner.scan(text),
    YAML::Nodes.parse(text),
    text.lines
  )
end

describe "partial comment ownership during import" do
  it "keeps later entry comments after two unsupported placements" do
    text = <<-YAML
      a:
        [ # first
        ]
      b:
        [ # second
        ]
      name: web # public
      YAML

    partial = import_source(text).as(KYAML::Importer::Rejected)

    partial.tree.to_any.should eq(KYAML.parse(text))
    partial.tree.comments.should eq([KYAML::Comment.new(" public", 7, 11)])

    doc = KYAML.parse_doc(text)

    doc.comments.map(&.text).should eq([" first", " second", " public"])

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      {
        a: [],
        b: [],
        name: "web", # public
      }

      KYAML
    error = expect_raises(KYAML::UnsupportedDocError) do
      doc.delete(["name"])
    end

    error.reason.should eq(KYAML::UnsupportedDocReason::UnsupportedCommentPlacement)
    error.source_line.should eq(2)
    error.source_column.should eq(5)
  end

  it "keeps a later winner while reporting the earlier discarded owner" do
    text = <<-YAML
      name: old # lost
      items:
        [ # unsupported
        ]
      name: web # winner
      YAML

    partial = import_source(text).as(KYAML::Importer::Rejected)

    partial.tree.to_any.as_h.keys.should eq(["name", "items"])
    partial.tree.comments.should eq([KYAML::Comment.new(" winner", 5, 11)])

    doc = KYAML.parse_doc(text)

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      {
        name: "web", # winner
        items: [],
      }

      KYAML

    error = expect_raises(KYAML::UnsupportedDocError) do
      doc.delete(["name"])
    end

    error.reason.should eq(KYAML::UnsupportedDocReason::AmbiguousCommentOwner)
    error.source_line.should eq(1)
    error.source_column.should eq(11)
  end

  it "keeps the null root of a comment-only document" do
    partial = import_source("# only\n").as(KYAML::Importer::Rejected)

    partial.tree.to_any.raw.should be_nil
    partial.tree.comments.should be_empty
  end

  it "propagates structural errors after an unsupported placement" do
    text = "items:\n  [ # unsupported\n  ]\n"

    expect_raises(ArgumentError) do
      KYAML::Importer.import(
        KYAML.parse("42"),
        KYAML::CommentScanner.scan(text),
        YAML::Nodes.parse(text),
        text.lines
      )
    end
  end

  it "keeps a dash comment on the following mapping after an unsupported placement" do
    doc = KYAML.parse_doc(<<-YAML)
      bad:
        [ # lost
        ]
      items:
        - a: 1
        - # second
          b: 2
      YAML

    doc.comments.map(&.text).should eq([" lost", " second"])

    output = doc.to_kyaml

    output.should_not contain("# lost")
    output.should contain("    },\n    # second\n    {\n      b: 2,")
    KYAML.parse_doc(output).to_kyaml.should eq(output)
  end

  it "does not move a comment on an implicit null to the next element" do
    doc = KYAML.parse_doc(<<-YAML)
      items:
        - # blank
        - value
      YAML

    doc.comments.should eq([KYAML::Comment.new(" blank", 2, 5)])
    doc.to_kyaml.should_not contain("# blank")
    doc.root["items"][0].raw.should be_nil
  end
end

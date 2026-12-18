require "./spec_helper"

describe "importing comments through anchors and aliases" do
  it "keeps only the first anchor declaration comment instance and attaches direct alias comments to the alias instances" do
    doc = KYAML.parse_doc(<<-YAML)
      base: &b
        x: 1 # inside
      copy: # gap
        *b # occurrence
      items:
        - *b # first
        # next
        - *b
      YAML

    expected = <<-KYAML
      ---
      {
        base: {
          x: 1, # inside
        },
        # gap
        copy: {
          x: 1,
        }, # occurrence
        items: [
          {
            x: 1,
          }, # first
          # next
          {
            x: 1,
          },
        ],
      }

      KYAML

    comments = [
      KYAML::Comment.new(" inside", 2, 8),
      KYAML::Comment.new(" gap", 3, 7),
      KYAML::Comment.new(" occurrence", 4, 6),
      KYAML::Comment.new(" first", 6, 8),
      KYAML::Comment.new(" next", 7, 3),
    ]
    doc.comments.should eq(comments)
    doc.to_kyaml.should eq(expected)
    doc.clone.comments.should eq(comments)
    doc.clone.to_kyaml.should eq(expected)
    KYAML.parse(expected).should eq(doc.root)

    snapshot = doc.root
    snapshot["items"][0].as_h["x"] = KYAML::Any.new(9)
    snapshot["items"][1]["x"].as_i.should eq(1)
    snapshot["base"]["x"].as_i.should eq(1)
    doc.root["items"][0]["x"].as_i.should eq(1)
  end

  it "distinguishes between comments made before and after an anchored flow opener bracket" do
    doc = KYAML.parse_doc(<<-YAML)
      base: &b # gap
        { # first
          x: 1}
      copy: *b
      YAML

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      {
        # gap
        base: {
          # first
          x: 1,
        },
        copy: {
          x: 1,
        },
      }

      KYAML

    doc.comments.should eq([
      KYAML::Comment.new(" gap", 1, 10),
      KYAML::Comment.new(" first", 2, 5),
    ])
  end

  it "uses the dashes indentation for comments inside an anchored block sequence" do
    doc = KYAML.parse_doc(<<-YAML)
      base: &b
        - one
        # next
        - two
      copy: *b
      YAML

    expected = <<-KYAML
      ---
      {
        base: [
          "one",
          # next
          "two",
        ],
        copy: [
          "one",
          "two",
        ],
      }

      KYAML

    doc.comments.should eq([KYAML::Comment.new(" next", 3, 3)])
    doc.to_kyaml.should eq(expected)
  end

  it "treats a merge-key as a literal string when its alias references a scalar" do
    doc = KYAML.parse_doc(<<-YAML)
      s: &s 7
      r: # gap
        <<: *s # literal
      YAML

    expected = <<-KYAML
      ---
      {
        s: 7,
        # gap
        r: {
          "<<": 7, # literal
        },
      }

      KYAML
    doc.comments.should eq([
      KYAML::Comment.new(" gap", 2, 4),
      KYAML::Comment.new(" literal", 3, 10),
    ])
    doc.root["r"]["<<"].as_i.should eq(7)
    doc.to_kyaml.should eq(expected)
  end

  it "retains a removed alias merge entry's comment in the snapshot and omits it from output" do
    doc = KYAML.parse_doc(<<-YAML)
      base: &b {x: 1}
      result:
        <<: *b # removed
      YAML
    expected = <<-KYAML
      ---
      {
        base: {
          x: 1,
        },
        result: {
          x: 1,
        },
      }

      KYAML

    doc.root["result"]["x"].as_i.should eq(1)
    doc.comments.should eq([KYAML::Comment.new(" removed", 3, 10)])
    doc.to_kyaml.should eq(expected)
    doc.clone.to_kyaml.should eq(expected)
  end

  it "preserves the parse failure for an unknown alias" do
    expect_raises(KYAML::ParseError, /Unknown anchor/) do
      KYAML.parse_doc("copy: *missing\n")
    end
  end
end

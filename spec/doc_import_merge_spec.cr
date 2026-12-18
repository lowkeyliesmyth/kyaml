require "./spec_helper"

describe "importing comments through inline YAML merges" do
  it "keeps merge sequence order and attaches the explicit winner's comment to its own entry" do
    doc = KYAML.parse_doc(<<-YAML)
      target:
        <<: [{x: 1, a: 3}, {x: 2, b: 4}]
        x: 9 # winnerrrrr
      YAML

    expected = <<-KYAML
      ---
      {
        target: {
          x: 9, # winnerrrrr
          b: 4,
          a: 3,
        },
      }

      KYAML

    doc.root["target"].as_h.keys.should eq(["x", "b", "a"])
    doc.root["target"]["x"].as_i.should eq(9)
    doc.comments.should eq([KYAML::Comment.new(" winnerrrrr", 3, 8)])
    doc.to_kyaml.should eq(expected)
    KYAML.parse(expected).should eq(doc.root)
  end

  it "keeps an explicit entry's comment when a later merge supplies its value" do
    doc = KYAML.parse_doc(<<-YAML)
      x: 9 # explicit
      <<: {x: 1}

      YAML
    expected = <<-KYAML
      ---
      {
        x: 1, # explicit
      }

      KYAML

    doc.root["x"].as_i.should eq(1)
    doc.comments.should eq([KYAML::Comment.new(" explicit", 1, 6)])
    doc.to_kyaml.should eq(expected)
  end

  it "keeps legacy behavior when a later merge replaces a commented value subtree" do
    doc = KYAML.parse_doc(<<-YAML)
      a:
        x: 1 # lost
      <<: {a: {y: 2}}

      YAML
    expected = <<-KYAML
      ---
      {
        a: {
          y: 2,
        },
      }

      KYAML

    doc.root["a"].as_h.keys.should eq(["y"])
    doc.comments.should eq([KYAML::Comment.new(" lost", 2, 8)])
    doc.to_kyaml.should eq(expected)
  end

  it "keeps header and enclosing-entry comments when an empty merge contributes nothing" do
    ["{}", "[]"].each do |operand|
      doc = KYAML.parse_doc(<<-YAML)
        # header
        ---
        outer: # gap
          <<: #{operand}
          keep: 1

        YAML

      expected = <<-KYAML
        # header
        ---
        {
          # gap
          outer: {
            keep: 1,
          },
        }

        KYAML

      doc.root["outer"].as_h.keys.should eq(["keep"])
      doc.comments.should eq([
        KYAML::Comment.new(" header", 1, 1),
        KYAML::Comment.new(" gap", 3, 8),
      ])
      doc.to_kyaml.should eq(expected)
      doc.clone.to_kyaml.should eq(expected)
    end
  end

  it "keeps legacy behavior when a removed merge entry owns a comment but contributes nothing" do
    ["{}", "[]"].each do |operand|
      doc = KYAML.parse_doc(<<-YAML)
        outer: # gap-removed
          <<: #{operand} # inner-kept
          keep: 1

        YAML

      expected = <<-KYAML
        ---
        {
          # gap-removed
          outer: {
            keep: 1,
          },
        }

        KYAML

      comments = [
        KYAML::Comment.new(" gap-removed", 1, 8),
        KYAML::Comment.new(" inner-kept", 2, 10),
      ]
      doc.root["outer"].as_h.keys.should eq(["keep"])
      doc.comments.should eq(comments)
      doc.to_kyaml.should eq(expected)
    end
  end
end

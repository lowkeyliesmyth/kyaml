require "./spec_helper"

describe "importing comment-free normalized docs" do
  it "keeps the finale dupe value at the first occurrence's position" do
    doc = KYAML.parse_doc(<<-YAML)
      a: 1
      b: 2
      a: 3
      YAML
    expected = <<-KYAML
      ---
      {
        a: 3,
        b: 2,
      }

      KYAML

    doc.root.as_h.keys.should eq(["a", "b"])
    doc.root["a"].as_i.should eq(3)
    doc.comments.should be_empty
    doc.to_kyaml.should eq(expected)
  end

  it "quotes the surviving key when two scalar keys normalize to the same text" do
    doc = KYAML.parse_doc(<<-YAML)
      1: one
      "1": uno
      YAML
    expected = <<-KYAML
      ---
      {
        "1": "uno",
      }

      KYAML

    doc.root.as_h.keys.should eq(["1"])
    doc.root["1"].as_s.should eq("uno")
    doc.to_kyaml.should eq(expected)
  end

  it "expands repeated aliases and keeps a later explicit value over a merged default" do
    doc = KYAML.parse_doc(<<-YAML)
      base: &base {x: 1, y: 2}
      copies: [*base, *base]
      result: {<<: *base, x: 3}
      YAML

    expected = KYAML.parse(<<-YAML)
      base: {x: 1, y: 2}
      copies: [{x: 1, y: 2}, {x: 1, y: 2}]
      result: {x: 3, y: 2}
      YAML

    doc.root.should eq(expected)
    doc.comments.should be_empty
    KYAML.parse(doc.to_kyaml).should eq(expected)
  end

  it "still rejects comment-free anchor in strict-mode" do
    expect_raises(KYAML::AnchorError, /Anchors are not allowed/) do
      KYAML.parse_doc("&root\n{a: 1}\n", strict: true)
    end
  end
end

describe "importing comments on duplicate mapping keys" do
  it "moves the winning occurrence's comment and its value to the first key's position" do
    doc = KYAML.parse_doc(<<-YAML)
      target: old
      keep: true # other
      target: new # winner
      YAML

    expected = <<-KYAML
      ---
      {
        target: "new", # winner
        keep: true, # other
      }

      KYAML
    comments = [
      KYAML::Comment.new(" winner", 3, 13),
      KYAML::Comment.new(" other", 2, 12),
    ]

    doc.root.as_h.keys.should eq(["target", "keep"])
    doc.root["target"].as_s.should eq("new")
    doc.comments.should eq(comments)
    doc.to_kyaml.should eq(expected)
    doc.clone.comments.should eq(comments)
    doc.clone.to_kyaml.should eq(expected)
    KYAML.parse(expected).should eq(doc.root)
  end

  it "keeps the winner of a scalar key collision inside a sequence mapping" do
    doc = KYAML.parse_doc(<<-YAML)
      items:
        - 1: old
          keep: true
          "1": new # winner
      YAML
    expected = <<-KYAML
      ---
      {
        items: [{
          "1": "new", # winner
          keep: true,
        }],
      }

      KYAML
    entry = doc.root["items"][0]
    entry.as_h.keys.should eq(["1", "keep"])
    entry["1"].as_s.should eq("new")
    doc.comments.should eq([KYAML::Comment.new(" winner", 4, 14)])
    doc.to_kyaml.should eq(expected)
  end

  it "keeps legacy bytes and source-order comments when a middle occurrence loses a subtree" do
    doc = KYAML.parse_doc(<<-YAML)
      target: old
      keep: true # other
      target:
        # late discarded subtree
        mid: 2
      target: new # winner
      YAML

    # expected = "---\n{\n  target: \"new\",\n  keep: true, # other\n}\n"
    expected = <<-KYAML
      ---
      {
        target: "new",
        keep: true, # other
      }

      KYAML
    comments = [
      KYAML::Comment.new(" other", 2, 12),
      KYAML::Comment.new(" late discarded subtree", 4, 3),
      KYAML::Comment.new(" winner", 6, 13),
    ]

    doc.root["target"].as_s.should eq("new")
    doc.comments.should eq(comments)
    doc.to_kyaml.should eq(expected)
    doc.clone.comments.should eq(comments)
    doc.clone.to_kyaml.should eq(expected)
  end
end

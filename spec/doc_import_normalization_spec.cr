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

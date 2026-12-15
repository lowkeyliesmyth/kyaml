require "./spec_helper"

describe "whole-sequence cuddling" do
  cases = [
    {
      "empty outer sequence",
      "[]",
      "[]",
    },
    {
      "mapping children",
      "[{a: 1}, {b: 2}]",
      "[{\n  a: 1,\n}, {\n  b: 2,\n}]",
    },
    {
      "sequence children",
      "[[1], [2]]",
      "[[\n  1,\n], [\n  2,\n]]",
    },
    {
      "mixed children",
      "[{a: 1}, [2]]",
      "[{\n  a: 1,\n}, [\n  2,\n]]",
    },
    {
      "empty children",
      "[{}, []]",
      "[{}, []]",
    },
    {
      "empty first mapping",
      "[{}, {a: 1}]",
      "[{}, {\n  a: 1,\n}]",
    },
    {
      "empty last sequence",
      "[[1], []]",
      "[[\n  1,\n], []]",
    },
    {
      "late scalar",
      "[{}, [], 3]",
      "[\n  {},\n  [],\n  3,\n]",
    },
  ]

  cases.each do |name, input, expected|
    it "emits #{name} consistently" do
      doc = KYAML.parse_doc(input)
      value = doc.root.raw

      2.times do
        KYAML.emit(value).should eq(expected)

        io = IO::Memory.new
        KYAML::Emitter.new(io).emit(value)
        io.to_s.should eq(expected)

        doc.to_kyaml.should eq("---\n#{expected}\n")
      end

      KYAML.parse(expected).should eq(doc.root)
      KYAML.parse_doc(doc.to_kyaml).to_kyaml.should eq(doc.to_kyaml)
    end
  end
end

describe "legacy sequence cuddling" do
  it "preserves legacy formatting when a non-editable doc has no source nodes" do
    doc = KYAML::Doc.new(
      KYAML.parse("[{}, []]"),
      [KYAML::Comment.new(" note", 1, 1)]
    )

    expected = <<-KYAML
      ---
      [
        {},
        [],
      ]

      KYAML

    doc.to_kyaml.should eq(expected)
  end

  it "preserves legacy formatting for an uncommented sibling in a rejected doc" do
    doc = KYAML.parse_doc(<<-YAML)
      items: [{}, []]
      other: [
        # unsupported
      ]
      YAML

    expected = <<-KYAML
      ---
      {
        items: [
          {},
          [],
        ],
        other: [],
      }

      KYAML

    doc.to_kyaml.should eq(expected)
  end
end

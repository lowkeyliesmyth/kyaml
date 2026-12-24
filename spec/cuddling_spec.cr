require "./spec_helper"

private struct CuddlingFixture
  include KYAML::Serializable

  getter items : Array(KYAML::Any)

  def initialize(@items)
  end
end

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
      <<-KYAML,
        [{
          a: 1,
        }, {
          b: 2,
        }]
        KYAML
    },
    {
      "sequence children",
      "[[1], [2]]",
      <<-KYAML,
        [[
          1,
        ], [
          2,
        ]]
        KYAML
    },
    {
      "mixed children",
      "[{a: 1}, [2]]",
      <<-KYAML,
        [{
          a: 1,
        }, [
          2,
        ]]
        KYAML
    },
    {
      "empty children",
      "[{}, []]",
      "[{}, []]",
    },
    {
      "empty first mapping",
      "[{}, {a: 1}]",
      <<-KYAML,
        [{}, {
          a: 1,
        }]
        KYAML
    },
    {
      "empty last sequence",
      "[[1], []]",
      <<-KYAML,
        [[
          1,
        ], []]
        KYAML
    },
    {
      "a multiline string in a child sequence",
      %([["first\\nsecond"], {}]),
      <<-'KYAML',
        [[
          "\
            first\n\
            second",
        ], {}]
        KYAML
    },
    {
      "late scalar",
      "[{}, [], 3]",
      <<-KYAML,
        [
          {},
          [],
          3,
        ]
        KYAML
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

      reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)
      reparsed.root.should eq(doc.root)
      reparsed.to_kyaml.should eq("---\n#{expected}\n")
    end

    it "builds #{name} as a root sequence" do
      items = KYAML.parse(input).as_a

      2.times do
        output = KYAML.build do |builder|
          builder.sequence do
            items.each { |item| builder.scalar(item) }
          end
        end

        output.should eq(expected)
        KYAML.parse(output).as_a.should eq(items)
      end
    end

    it "serializes #{name} inside a mapping field" do
      fixture = CuddlingFixture.new(KYAML.parse(input).as_a)
      # adjust indentation to account for the surrounding mapping
      nested = expected.gsub("\n", "\n  ")
      mapping = "{\n  items: #{nested},\n}"

      output = fixture.to_kyaml
      output.should eq(mapping)
      fixture.to_kyaml.should eq(mapping)

      reparsed = CuddlingFixture.from_kyaml(output)
      reparsed.items.should eq(fixture.items)
      reparsed.to_kyaml.should eq(mapping)
    end
  end

  it "recomputes cuddling after appending and deleting a scalar" do
    doc = KYAML.parse_doc("[{}, []]")
    cuddled = "---\n[{}, []]\n"
    expanded = "---\n[\n  {},\n  [],\n  3,\n]\n"

    doc.to_kyaml.should eq(cuddled)

    doc.append([] of String, 3).should be_true

    2.times { doc.to_kyaml.should eq(expanded) }

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(expanded)

    doc.delete({2}).should be_true

    2.times { doc.to_kyaml.should eq(cuddled) }

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(cuddled)
  end
end

describe "sequence cuddling in uneditable docs" do
  it "cuddles eligible collections in an uneditable doc" do
    doc = KYAML::Doc.new(
      KYAML.parse("[{}, []]"),
      [KYAML::Comment.new(" note", 1, 1)]
    )

    expected = <<-KYAML
      ---
      [{}, []]

      KYAML

    doc.to_kyaml.should eq(expected)
  end

  it "cuddles an eligible sibling when another sequence contains an unsupported comment" do
    doc = KYAML.parse_doc(<<-YAML)
      items: [{}, []]
      other:
        [ # unsupported
        ]
      YAML

    expected = <<-KYAML
      ---
      {
        items: [{}, []],
        other: [],
      }

      KYAML

    doc.to_kyaml.should eq(expected)
  end

  it "cuddles sequences with comments inside their child mappings" do
    doc = KYAML.parse_doc(<<-YAML)
      items:
        - a: 1 # inside
        - b: 2
      plain: [{a: 1}, {b: 2}]
      other:
        [ # unsupported
        ]
      YAML

    expected = <<-KYAML
      ---
      {
        items: [{
          a: 1, # inside
        }, {
          b: 2,
        }],
        plain: [{
          a: 1,
        }, {
          b: 2,
        }],
        other: [],
      }

      KYAML

    doc.to_kyaml.should eq(expected)
    doc.clone.to_kyaml.should eq(expected)
    doc.comments.map(&.text).should eq([" inside", " unsupported"])
    KYAML.parse(expected).should eq(doc.root)
  end
end

describe "whole-sequence cuddling with comments" do
  cases = [
    {
      "a leading comment on the last element separates every element",
      <<-YAML,
        items: [{}, [],
          # before
          {}]
        YAML
      <<-KYAML,
        [
            {},
            [],
            # before
            {},
          ]
        KYAML
    },
    {
      "a trailing comment on a middle element separates every element",
      <<-YAML,
        items: [{}, [], # after
          {}]
        YAML
      <<-KYAML,
        [
            {},
            [], # after
            {},
          ]
        KYAML
    },
    {
      "a sequence tail stays inside the uncuddled sequence",
      <<-YAML,
        items: [{}, [],
          # tail
        ]
        YAML
      <<-KYAML,
        [
            {},
            [],
            # tail
          ]
        KYAML
    },
    {
      "a mapping entry comment allows outer cuddling",
      <<-YAML,
        items:
          - a: 1 # inside
          - b: 2
        YAML
      <<-KYAML,
        [{
            a: 1, # inside
          }, {
            b: 2,
          }]
        KYAML
    },
    {
      "a child element comment prevents only inner cuddling",
      <<-YAML,
        items: [[{}, # inner
          []], {}]
        YAML
      <<-KYAML,
        [[
            {}, # inner
            [],
          ], {}]
        KYAML
    },
    {
      "a child sequence tail prevents only inner cuddling",
      <<-YAML,
        items: [[{},
          # inner tail
        ], {}]
        YAML
      <<-KYAML,
        [[
            {},
            # inner tail
          ], {}]
        KYAML
    },
    {
      "an empty mapping retains its tail inside a cuddled sequence",
      <<-YAML,
        items: [{
          # map tail
        }, []]
        YAML
      <<-KYAML,
        [{
            # map tail
          }, []]
        KYAML
    },
  ]

  cases.each do |name, input, sequence|
    it name do
      doc = KYAML.parse_doc(input)
      root = doc.root
      comments = doc.comments
      expected = "---\n{\n  items: #{sequence},\n}\n"

      # Confirm the parsed document is editable through the public mutation interface.
      doc.clone.rename(["items"], "items").should be_false

      2.times do
        doc.to_kyaml.should eq(expected)
        doc.root.should eq(root)
        doc.comments.should eq(comments)
      end

      reparsed = KYAML.parse_doc(expected)
      reparsed.root.should eq(root)
      reparsed.comments.map(&.text).should eq(comments.map(&.text))
      reparsed.to_kyaml.should eq(expected)
    end
  end
end

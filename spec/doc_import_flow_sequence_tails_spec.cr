require "./spec_helper"

describe "comments at the end of parsed flow lists" do
  it "keeps comments after the last item in order and writes each map on its own lines" do
    doc = KYAML.parse_doc(<<-YAML)
      items: # gap
        [
          {a: 1},
          {b: 2},
          # first
          # second
        ]
      YAML
    expected = <<-KYAML
      ---
      {
        # gap
        items: [
          {
            a: 1,
          },
          {
            b: 2,
          },
          # first
          # second
        ],
      }

      KYAML
    comments = [
      KYAML::Comment.new(" gap", 1, 8),
      KYAML::Comment.new(" first", 5, 5),
      KYAML::Comment.new(" second", 6, 5),
    ]

    doc.comments.should eq(comments)
    doc.to_kyaml.should eq(expected)
    copy = doc.clone
    copy.comments.should eq(comments)
    copy.to_kyaml.should eq(expected)
    doc.to_kyaml.should eq(expected)
    KYAML.parse(expected).should eq(doc.root)
  end

  it "keeps a comment after the last item of a nested list separate from a comment after the last item of the outer list" do
    doc = KYAML.parse_doc(<<-YAML)
      [
        [1,
         # inner
        ],
        # outer
      ]
      YAML

    expected = <<-KYAML
      ---
      [
        [
          1,
          # inner
        ],
        # outer
      ]

      KYAML

    doc.comments.should eq([
      KYAML::Comment.new(" inner", 3, 4),
      KYAML::Comment.new(" outer", 5, 3),
    ])
    doc.to_kyaml.should eq(expected)
    KYAML.parse(expected).should eq(doc.root)
  end

  it "keeps the entry comment separate from the empty sequence's tail" do
    doc = KYAML.parse_doc(<<-YAML)
      items: # gap
        [
          # empty
        ]
      YAML

    expected = <<-KYAML
      ---
      {
        # gap
        items: [
          # empty
        ],
      }

      KYAML

    doc.root["items"].as_a.should be_empty
    doc.comments.should eq([
      KYAML::Comment.new(" gap", 1, 8),
      KYAML::Comment.new(" empty", 3, 5),
    ])
    doc.to_kyaml.should eq(expected)
    doc.clone.to_kyaml.should eq(expected)
  end

  it "keeps an empty sequence's tail inside a cuddled parent" do
    text = <<-KYAML
      ---
      [[
        # inner
      ], {}]

      KYAML

    doc = KYAML.parse_doc(text, strict: true)
    doc.comments.should eq([KYAML::Comment.new(" inner", 3, 3)])
    doc.to_kyaml.should eq(text)
  end

  it "preserves root tail comments through snapshots, cloning, and strict reparsing" do
    doc = KYAML.parse_doc("[\n    # first\n    #  second\n]\n")

    comments = [
      KYAML::Comment.new(" first", 2, 5),
      KYAML::Comment.new("  second", 3, 5),
    ]

    expected = <<-KYAML
      ---
      [
        # first
        #  second
      ]

      KYAML

    copy = doc.clone
    doc.comments.clear
    doc.root.as_a << KYAML::Any.new("detached")

    [doc, copy].each do |candidate|
      candidate.root.as_a.should be_empty
      2.times { KYAML.emit_doc(candidate).should eq(expected) }
      candidate.comments.should eq(comments)
    end

    reparsed = KYAML.parse_doc(doc.to_kyaml, strict: true)

    reparsed.comments.should eq([
      KYAML::Comment.new(" first", 3, 3),
      KYAML::Comment.new("  second", 4, 3),
    ])
    reparsed.to_kyaml.should eq(expected)
  end

  it "keeps the entry comment when replacing the empty sequence" do
    doc = KYAML.parse_doc(<<-YAML)
      items: [
        # inside
      ] # outside
      YAML

    expected = <<-KYAML
      ---
      {
        items: [
          # inside
        ], # outside
      }

      KYAML

    doc.set(["items"], [] of String).should be_false
    doc.to_kyaml.should eq(expected)

    doc.set(["items"], "ready").should be_true
    doc.comments.should eq([KYAML::Comment.new(" outside", 3, 3)])

    doc.to_kyaml.should eq(<<-KYAML)
      ---
      {
        items: "ready", # outside
      }

      KYAML
  end

  it "rejects an unterminated sequence containing a standalone comment" do
    expect_raises(KYAML::ParseError) do
      KYAML.parse_doc("[\n  # tail\n", strict: true)
    end
  end

  it "keeps a comment above a later item and a comment after the last item" do
    doc = KYAML.parse_doc(<<-YAML)
      items: # gap
        [
          1,
          # between
          2,
          # tail
        ]
      YAML

    expected = <<-KYAML
      ---
      {
        # gap
        items: [
          1,
          # between
          2,
          # tail
        ],
      }

      KYAML
    comments = [
      KYAML::Comment.new(" gap", 1, 8),
      KYAML::Comment.new(" between", 4, 5),
      KYAML::Comment.new(" tail", 6, 5),
    ]

    doc.comments.should eq(comments)
    doc.to_kyaml.should eq(expected)
    doc.clone.comments.should eq(comments)
    doc.clone.to_kyaml.should eq(expected)
    KYAML.parse(expected).should eq(doc.root)
  end
end

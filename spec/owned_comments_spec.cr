require "./spec_helper"

private def owned_comments_tree(input : String) : KYAML::Owned::Tree
  KYAML::Owned::Tree.from_any(KYAML.parse(input))
end

private def owned_comments_render(tree : KYAML::Owned::Tree) : String
  String.build do |io|
    KYAML::OwnedEmitter.new(io).emit_doc(tree)
  end
end

# Return every comment slot in the emission order for this fixture.
private def owned_comments_slots(
  tree : KYAML::Owned::Tree,
) : Array(Array(KYAML::Comment))
  mapping = tree.root.as(KYAML::Owned::Mapping)
  entry = mapping.entries.first
  sequence = entry.value.as(KYAML::Owned::Sequence)
  element = sequence.elements.first
  nested = element.value.as(KYAML::Owned::Mapping)
  nested_entry = nested.entries.first

  [
    tree.header,
    entry.leading,
    element.leading,
    nested_entry.leading,
    nested_entry.trailing,
    nested.tail,
    element.trailing,
    sequence.tail,
    entry.trailing,
    mapping.tail,
  ]
end

private def owned_comments_fixture : KYAML::Owned::Tree
  tree = owned_comments_tree(%({"items": [{"a": 1}]}))

  owned_comments_slots(tree).each_with_index do |slot, index|
    slot << KYAML::Comment.new(" c#{index}", 20 - index, index + 1)
  end

  tree
end

describe "storing and writing out 'owned' comments" do
  it "lists comments in output order with their original line and column numbers" do
    tree = owned_comments_fixture
    comments = tree.comments

    comments.map(&.text).should eq((0...10).map { |index| " c#{index}" })
    comments.map(&.line).should eq((0...10).map { |index| 20 - index })
    comments.map(&.column).should eq((0...10).map { |index| index + 1 })
  end

  it "keeps the original comments when the returned list or a copy's comments are cleared" do
    tree = owned_comments_fixture
    expected = tree.comments
    snapshot = tree.comments
    copy = tree.clone

    snapshot.clear
    tree.comments.should eq(expected)
    copy.comments.should eq(expected)

    originals = owned_comments_slots(tree)
    copies = owned_comments_slots(copy)

    copies.each_with_index do |slot, index|
      slot.should_not be(originals[index])
      slot.clear
    end

    copy.comments.should be_empty
    tree.comments.should eq(expected)
  end

  it "writes every kind of comment in the same order as the comment list" do
    tree = owned_comments_fixture
    expected = <<-KYAML
      # c0
      ---
      {
        # c1
        items: [
          # c2
          {
            # c3
            a: 1, # c4
            # c5
          }, # c6
          # c7
        ], # c8
        # c9
      }

      KYAML

    output = owned_comments_render(tree)

    output.should eq(expected)
    KYAML.parse_doc(output).comments.map(&.text).should eq(tree.comments.map(&.text))
    KYAML.parse(output).should eq(tree.to_any)

    3.times do
      owned_comments_render(tree).should eq(expected)
    end
  end

  it "keeps list items uncuddled when the list itself or its items have comments" do
    ["leading", "trailing", "tail"].each do |placement|
      tree = owned_comments_tree(%([{"a": 1}, {"a": 2}]))
      sequence = tree.root.as(KYAML::Owned::Sequence)
      comment = KYAML::Comment.new(" note", 1, 1)

      case placement
      when "leading"
        sequence.elements.first.leading << comment
      when "trailing"
        sequence.elements.last.trailing << comment
      else
        sequence.tail << comment
      end

      output = owned_comments_render(tree)

      output.starts_with?("---\n[\n").should be_true
      KYAML.parse_doc(output).comments.map(&.text).should eq([" note"])
      KYAML.parse(output).should eq(tree.to_any)
    end
  end

  it "keeps comments cuddled when they belong to entries inside the maps" do
    tree = owned_comments_tree(%([{"a": 1}, {"a": 2}]))
    sequence = tree.root.as(KYAML::Owned::Sequence)
    mapping = sequence.elements.first.value.as(KYAML::Owned::Mapping)
    mapping.entries.first.leading << KYAML::Comment.new(" inner", 1, 1)

    expected = <<-KYAML
      ---
      [{
        # inner
        a: 1,
      }, {
        a: 2,
      }]

      KYAML

    owned_comments_render(tree).should eq(expected)
  end

  it "writes a trailing comment inside an empty map" do
    tree = owned_comments_tree("{}")
    tree.root.as(KYAML::Owned::Mapping).tail << KYAML::Comment.new(" tail", 1, 1)

    owned_comments_render(tree).should eq(<<-KYAML)
      ---
      {
        # tail
      }

      KYAML
  end

  it "writes several trailing comments in the order they were added" do
    tree = owned_comments_tree(%({"a": 1}))
    entry = tree.root.as(KYAML::Owned::Mapping).entries.first
    entry.trailing << KYAML::Comment.new(" first", 4, 1)
    entry.trailing << KYAML::Comment.new(" second", 2, 1)

    output = owned_comments_render(tree)

    output.should eq(<<-KYAML)
      ---
      {
        a: 1, # first
        # second
      }

      KYAML
    tree.comments.map(&.text).should eq([" first", " second"])
    KYAML.parse_doc(output).comments.map(&.text).should eq([" first", " second"])
  end

  it "writes empty sequence tails in order and keeps cloned tails independent" do
    tree = owned_comments_tree("[]")
    sequence = tree.root.as(KYAML::Owned::Sequence)
    comments = [
      KYAML::Comment.new(" first", 2, 3),
      KYAML::Comment.new(" second", 3, 3),
    ]
    sequence.tail.concat(comments)
    copy = tree.clone

    expected = <<-KYAML
      ---
      [
        # first
        # second
      ]

      KYAML

    copy.root.as(KYAML::Owned::Sequence).tail.should_not be(sequence.tail)

    [tree, copy].each do |candidate|
      2.times { owned_comments_render(candidate).should eq(expected) }
      candidate.comments.should eq(comments)
    end

    sequence.tail.clear
    owned_comments_render(tree).should eq("---\n[]\n")
    owned_comments_render(copy).should eq(expected)
  end

  it "keeps the parent cuddled when an empty child sequence has a tail" do
    tree = owned_comments_tree("[[], {}]")
    parent = tree.root.as(KYAML::Owned::Sequence)
    child = parent.elements.first.value.as(KYAML::Owned::Sequence)
    child.tail << KYAML::Comment.new(" inner", 2, 3)

    owned_comments_render(tree).should eq(<<-KYAML)
      ---
      [[
        # inner
      ], {}]

      KYAML
  end
end

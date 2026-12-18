require "./spec_helper"
require "./repeated_key_fixtures_spec"

private def check_root(actual : KYAML::Any, expected : KYAML::Any) : Nil
  actual.should eq(expected)
  # Mapping equality ignores key order.
  if expected.raw.is_a?(Hash)
    actual.as_h.keys.should eq(expected.as_h.keys)
  end
end

private def check_emission(doc : KYAML::Doc, expected : String) : Nil
  KYAML.emit_doc(doc).should eq(expected)
  doc.to_kyaml.should eq(expected)

  emitted = IO::Memory.new
  KYAML.emit_doc(doc, emitted)
  emitted.to_s.should eq(expected)

  converted = IO::Memory.new
  doc.to_kyaml(converted)
  converted.to_s.should eq(expected)
end

describe "KYAML compatibility with 0.3.x inputs" do
  mapping_root = KYAML::Any.new({
    "apiVersion" => KYAML::Any.new("v1"),
    "metadata"   => KYAML::Any.new({
      "name"   => KYAML::Any.new("demo"),
      "labels" => KYAML::Any.new({
        "app" => KYAML::Any.new("demo"),
      }),
    }),
    "replicas" => KYAML::Any.new(2),
  })
  mapping_comments = [
    KYAML::Comment.new(" service settings", 1, 1),
    KYAML::Comment.new(" API version", 3, 1),
    KYAML::Comment.new(" stable API", 4, 16),
    KYAML::Comment.new(" service identity", 6, 3),
    KYAML::Comment.new(" display name", 7, 14),
    KYAML::Comment.new(" labels tail", 10, 5),
    KYAML::Comment.new(" metadata tail", 11, 3),
    KYAML::Comment.new(" next sibling", 12, 1),
    KYAML::Comment.new(" mapping tail", 14, 1),
  ]

  scalar_root = KYAML::Any.new({
    "target" => KYAML::Any.new("new"),
    "keep"   => KYAML::Any.new(true),
  })
  subtree_root = KYAML::Any.new({
    "target" => KYAML::Any.new({
      "new" => KYAML::Any.new(2),
    }),
    "keep" => KYAML::Any.new(true),
  })
  colliding_root = KYAML::Any.new({
    "1"    => KYAML::Any.new("new"),
    "keep" => KYAML::Any.new(true),
  })

  fixtures = [
    {
      name:                 "mapping-comments",
      root:                 mapping_root,
      source_comments:      mapping_comments,
      emitted_comment_text: mapping_comments.map(&.text),
    },
    {
      name:                 "empty-mapping",
      root:                 KYAML::Any.new({} of String => KYAML::Any),
      source_comments:      [] of KYAML::Comment,
      emitted_comment_text: [] of String,
    },
    {
      name:                 "empty-sequence",
      root:                 KYAML::Any.new([] of KYAML::Any),
      source_comments:      [] of KYAML::Comment,
      emitted_comment_text: [] of String,
    },
    {
      name:                 "duplicate-keys",
      root:                 scalar_root,
      source_comments:      [] of KYAML::Comment,
      emitted_comment_text: [] of String,
    },
    {
      name:            "duplicate-commented-key",
      root:            scalar_root,
      source_comments: [
        KYAML::Comment.new(" discarded", 1, 13),
        KYAML::Comment.new(" keep", 2, 12),
        KYAML::Comment.new(" winning dupe", 3, 13),
      ],
      emitted_comment_text: [" winning dupe", " keep"],
    },
    {
      name:                 "duplicate-subtree",
      root:                 subtree_root,
      source_comments:      [] of KYAML::Comment,
      emitted_comment_text: [] of String,
    },
    {
      name:            "duplicate-commented-subtree",
      root:            subtree_root,
      source_comments: [
        KYAML::Comment.new(" discarded subtree", 2, 3),
        KYAML::Comment.new(" winning subtree", 6, 3),
      ],
      emitted_comment_text: [" winning subtree"],
    },
    {
      name:                 "colliding-scalar-keys",
      root:                 colliding_root,
      source_comments:      [] of KYAML::Comment,
      emitted_comment_text: [] of String,
    },
    {
      name:            "colliding-commented-scalar-keys",
      root:            colliding_root,
      source_comments: [
        KYAML::Comment.new(" discarded", 1, 8),
        KYAML::Comment.new(" winning", 3, 11),
      ],
      emitted_comment_text: [" winning"],
    },
  ]

  fixtures.each do |fixture|
    name = fixture[:name]
    input = CompatibilityFixtures.input(name)
    expected = CompatibilityFixtures.output(name)

    it "reads the expected values and comments from #{name}" do
      check_root(KYAML.parse(input), fixture[:root])

      [KYAML.parse_doc(input), KYAML.parse_doc(IO::Memory.new(input))].each do |doc|
        check_root(doc.root, fixture[:root])
        doc.comments.should eq(fixture[:source_comments])
      end
    end

    it "writes #{name} consistently without changing the document" do
      doc = KYAML.parse_doc(input)
      3.times do
        check_emission(doc, expected)
        check_root(doc.root, fixture[:root])
        doc.comments.should eq(fixture[:source_comments])
      end
    end

    it "preserves values, key order, and emitted comments when reparsing #{name}" do
      original = KYAML.parse_doc(input)
      reparsed = KYAML.parse_doc(KYAML.emit_doc(original))

      check_root(reparsed.root, fixture[:root])
      reparsed.comments.map(&.text).should eq(fixture[:emitted_comment_text])
      KYAML.emit_doc(reparsed).should eq(expected)
    end
  end

  it "keeps nested mapping keys in their original order across roundtrips" do
    original = KYAML.parse_doc(CompatibilityFixtures.input("mapping-comments"))
    reparsed = KYAML.parse_doc(KYAML.emit_doc(original))

    [original, reparsed].each do |doc|
      root = doc.root
      root.as_h.keys.should eq(["apiVersion", "metadata", "replicas"])
      root["metadata"].as_h.keys.should eq(["name", "labels"])
      root["metadata"]["labels"].as_h.keys.should eq(["app"])
    end
  end

  it "rejects malformed input" do
    input = CompatibilityFixtures.input("malformed")

    expect_raises(KYAML::ParseError) { KYAML.parse(input) }
    expect_raises(KYAML::ParseError) { KYAML.parse(IO::Memory.new(input)) }
    expect_raises(KYAML::ParseError) { KYAML.parse_doc(input) }
    expect_raises(KYAML::ParseError) { KYAML.parse_doc(IO::Memory.new(input)) }
  end

  it "rejects list and map keys" do
    input = CompatibilityFixtures.input("non-scalar-key")

    expect_raises(KYAML::NonStringKeyError) { KYAML.parse(input) }
    expect_raises(KYAML::NonStringKeyError) { KYAML.parse(IO::Memory.new(input)) }
    expect_raises(KYAML::NonStringKeyError) { KYAML.parse_doc(input) }
    expect_raises(KYAML::NonStringKeyError) { KYAML.parse_doc(IO::Memory.new(input)) }
  end
end

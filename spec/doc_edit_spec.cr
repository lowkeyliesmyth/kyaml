require "./spec_helper"

# Verify that repeated emission preserves the live doc and that reparsing it results in the same values, comment text, and output.
private def edit_round_trip(doc : KYAML::Doc) : String
  root = doc.root
  comments = doc.comments
  output = doc.to_kyaml

  KYAML.emit_doc(doc).should eq(output)
  doc.root.should eq(root)
  doc.comments.should eq(comments)

  reparsed = KYAML.parse_doc(output)
  reparsed.root.should eq(root)
  reparsed.comments.map(&.text).should eq(comments.map(&.text))
  reparsed.to_kyaml.should eq(output)

  output
end

describe "comment ownership across repeated mapping edits" do
  it "keeps comments on renamed entries and never restores them on reused keys" do
    doc = KYAML.parse_doc(<<-YAML)
      # config
      ---
      kind: ConfigMap
      data: # settings
        old: blue # color
        keep: stable # retain
      metadata: {name: web}
      YAML

    original = doc.comments
    edit_round_trip(doc)

    doc.rename(["data"], "backup").should be_true
    edit_round_trip(doc).should contain("  # settings\n  backup: {")

    doc.rename({"backup", "old"}, "temp").should be_true
    edit_round_trip(doc).should contain(%(temp: "blue", # color))

    doc.rename({"backup", "temp"}, "color").should be_true
    doc.set({"backup", "old"}, "new").should be_true
    doc.set(["data"], {"fresh" => "value"}).should be_true

    doc.comments.should eq(original)

    edit_round_trip(doc).should eq(<<-KYAML)
      # config
      ---
      {
        kind: "ConfigMap",
        # settings
        backup: {
          color: "blue", # color
          keep: "stable", # retain
          old: "new",
        },
        metadata: {
          name: "web",
        },
        data: {
          fresh: "value",
        },
      }

      KYAML

    doc.delete(["backup"]).should be_true
    doc.comments.should eq([original.first])
    edit_round_trip(doc)

    doc.set(["backup"], {"color" => "blue"}).should be_true

    doc.root.as_h.keys.should eq(["kind", "metadata", "data", "backup"])
    doc.comments.should eq([original.first])
    edit_round_trip(doc).should contain("  backup: {\n    color: \"blue\",\n  },\n}")
  end

  it "preserves a renamed subtree on equality match and drops only its comments on a set replacement op" do
    doc = KYAML.parse_doc(<<-YAML)
      # service
      ---
      kind: Service
      metadata: # identity
        name: web # public
        labels: # routing
          tier: edge # old
          app: web
        # meta tail
      spec: {}
      YAML

    original = doc.comments
    edit_round_trip(doc)

    doc.rename({"metadata", "labels"}, "annotations").should be_true
    path = {"metadata", "annotations"}

    renamed = edit_round_trip(doc)
    renamed.should contain("    # routing\n    annotations: {")
    renamed.should contain(%(tier: "edge", # old))

    doc.set(path, {"app" => "web", "tier" => "edge"}).should be_false

    doc.root["metadata"]["annotations"].as_h.keys.should eq(["tier", "app"])
    doc.comments.should eq(original)
    edit_round_trip(doc).should eq(renamed)

    doc.set(path, {"app" => "api", "tier" => "edge"}).should be_true

    doc.root["metadata"]["annotations"].as_h.keys.should eq(["app", "tier"])
    doc.comments.should eq(original.reject { |comment| comment.text == " old" })

    edit_round_trip(doc).should eq(<<-KYAML)
      # service
      ---
      {
        kind: "Service",
        # identity
        metadata: {
          name: "web", # public
          # routing
          annotations: {
            app: "api",
            tier: "edge",
          },
          # meta tail
        },
        spec: {},
      }

      KYAML
  end

  it "keeps the mapping tail when its only entry is deleted and recreated" do
    doc = KYAML.parse_doc(<<-YAML)
      # service
      ---
      {
        metadata: {
          # routing
          labels: {
            app: web, # gone
          },
          # meta tail
        },
      }
      YAML

    survivors = [
      KYAML::Comment.new(" service", 1, 1),
      KYAML::Comment.new(" meta tail", 9, 5),
    ]

    edit_round_trip(doc)
    path = {"metadata", "labels"}

    doc.delete(path).should be_true
    doc.comments.should eq(survivors)

    edit_round_trip(doc).should eq(<<-KYAML)
      # service
      ---
      {
        metadata: {
          # meta tail
        },
      }

      KYAML

    doc.set(path, {"app" => "api"}).should be_true
    doc.comments.should eq(survivors)

    edit_round_trip(doc).should eq(<<-KYAML)
      # service
      ---
      {
        metadata: {
          labels: {
            app: "api",
          },
          # meta tail
        },
      }

      KYAML
  end
end

describe "sequence ownership across mapping edits" do
  source = <<-KYAML
    ---
    {
      spec: {
        # listeners
        ports: [
          # first
          # public
          {
            port: 80,
          }, # http
          {
            port: 443,
          }, # https
          # ports tail
        ], # exposed
        peers: [{}, []],
        # spec tail
      },
    }

    KYAML
  it "keeps sequence comments until an unequal replacement and then recomputes cuddling" do
    doc = KYAML.parse_doc(source)
    original = doc.comments

    edit_round_trip(doc).should eq(source)

    doc.rename({"spec", "ports"}, "targets").should be_true

    path = {"spec", "targets"}
    renamed = source.sub("ports:", "targets:")

    doc.comments.should eq(original)
    edit_round_trip(doc).should eq(renamed)

    doc.set(path, [{"port" => 80}, {"port" => 443}]).should be_false

    doc.comments.should eq(original)
    edit_round_trip(doc).should eq(renamed)

    # Only three of the five in-sequence comments should survive the next unequal set mutation
    survivors = [original.first, original[-2], original.last]

    doc.set(path, [{"port" => 8080}]).should be_true

    doc.comments.should eq(survivors)
    edit_round_trip(doc).should eq(<<-KYAML)
      ---
      {
        spec: {
          # listeners
          targets: [{
            port: 8080,
          }], # exposed
          peers: [{}, []],
          # spec tail
        },
      }

      KYAML

    doc.set(path, [8080]).should be_true

    doc.comments.should eq(survivors)
    edit_round_trip(doc).should eq(<<-KYAML)
      ---
      {
        spec: {
          # listeners
          targets: [
            8080,
          ], # exposed
          peers: [{}, []],
          # spec tail
        },
      }

      KYAML
  end

  it "rejects element deletion and removes only the whole entry's comments on deletion" do
    doc = KYAML.parse_doc(source)
    original = doc.comments

    expect_raises(KYAML::ExpectedMappingError) do
      doc.delete({"spec", "ports", "0"})
    end

    doc.comments.should eq(original)
    edit_round_trip(doc).should eq(source)

    doc.delete({"spec", "ports"}).should be_true

    doc.comments.should eq([KYAML::Comment.new(" spec tail", 17, 5)])

    edit_round_trip(doc).should eq(<<-KYAML)
      ---
      {
        spec: {
          peers: [{}, []],
          # spec tail
        },
      }

      KYAML
  end
end

describe "commented mapping positions" do
  [
    {"first", %w[app tier zone], "app"},
    {"middle", %w[app tier zone], "tier"},
    {"last", %w[app tier zone], "zone"},
    {"only", %w[app], "app"},
  ].each do |position, keys, key|
    it "keeps the #{position} entry in place until deletion" do
      source = keys.map { |name| "#{name}: old # #{name}" }.join("\n")
      doc = KYAML.parse_doc(source)
      original = doc.comments
      before = edit_round_trip(doc)

      renamed = keys.map { |name| name == key ? "label" : name }

      doc.rename([key], "label").should be_true

      doc.root.as_h.keys.should eq(renamed)
      doc.comments.should eq(original)
      edit_round_trip(doc).should eq(before.sub("  #{key}:", "  label:"))

      doc.set(["label"], "new").should be_true

      doc.root.as_h.keys.should eq(renamed)
      doc.comments.should eq(original)
      edit_round_trip(doc).should eq(before.sub(%(  #{key}: "old"), %(  label: "new")))

      doc.delete(["label"]).should be_true

      remaining = keys.reject { |name| name == key }

      doc.root.as_h.keys.should eq(remaining)
      doc.comments.should eq(original.reject { |comment| comment.text == " #{key}" })

      expected = remaining.empty? ? "---\n{}\n" : before.sub("  #{key}: \"old\", # #{key}\n", "")

      edit_round_trip(doc).should eq(expected)
    end
  end
end

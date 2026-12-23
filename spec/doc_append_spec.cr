require "./spec_helper"
require "./mutation_helpers_spec"

describe "KYAML::Doc#append" do
  it "appends each payload to the root as a single element" do
    doc = KYAML.parse_doc("[]")
    root = [] of String | Int32

    doc.append(root, [80]).should be_true
    doc.append(root, [80]).should be_true
    doc.append(root, {"port" => 443}).should be_true

    doc.root.should eq(KYAML.parse("[[80], [80], {port: 443}]"))
  end

  it "appends mapping entries to a sequence element in provided order" do
    doc = KYAML.parse_doc("{ports: [{port: 80}]}")
    path = {"ports", 0}

    doc.append(path, {:name => "web", :protocol => "TCP"}).should be_true

    doc.root["ports"][0].as_h.keys.should eq(%w[port name protocol])

    before = mutation_snapshot(doc)
    doc.append(path, {} of String => Int32).should be_false
    mutation_snapshot(doc).should eq(before)
  end

  it "rejects a batch when its normalized key would add a dupe" do
    doc = KYAML.parse_doc("replicas: 3 # keep\n")
    before = mutation_snapshot(doc)

    error = expect_raises(KYAML::AppendConflictError) do
      # Providing an empty path param targets the root node.
      doc.append([] of String, {:port => 80, :replicas => 3})
    end

    error.operation.should eq(KYAML::MutationOperation::Append)
    error.path.should be_empty
    error.key.should eq("replicas")

    mutation_snapshot(doc).should eq(before)
  end

  it "rejects trying to append a non-mapping payload to a mapping destination" do
    doc = KYAML.parse_doc("{metadata: {}}")
    before = mutation_snapshot(doc)

    error = expect_raises(KYAML::InvalidMutationValueError) do
      doc.append({"metadata"}, 42)
    end

    error.operation.should eq(KYAML::MutationOperation::Append)
    error.path.should eq(["metadata"])
    error.value_path.should be_empty

    mutation_snapshot(doc).should eq(before)
  end
end

describe "append ownership and payload isolation" do
  it "keeps element comments and appends without dropping the sequence tail" do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        # public
        80, # http
        # reserved
      ] # listeners
      YAML

    orig = doc.comments
    orig.map(&.text).should eq([" public", " http", " reserved", " listeners"])

    doc.append({"ports"}, 443).should be_true
    doc.root.should eq(KYAML.parse("{ports: [80, 443]}"))
    doc.comments.should eq(orig)

    expected = <<-KYAML
      ---
      {
        ports: [
          # public
          80, # http
          443,
          # reserved
        ], # listeners
      }

      KYAML

    doc.to_kyaml.should eq(expected)
    KYAML.emit_doc(doc).should eq(expected)

    reparsed = KYAML.parse_doc(expected, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.to_kyaml.should eq(expected)

    reparsed.delete({"ports", 0}).should be_true
    reparsed.comments.map(&.text).should eq([" reserved", " listeners"])

    reparsed.append({"ports"}, 8443).should be_true

    reparsed.to_kyaml.should eq(<<-KYAML)
      ---
      {
        ports: [
          443,
          8443,
          # reserved
        ], # listeners
      }

      KYAML
  end

  it "keeps existing entry comments and appends a batch in order before the mapping tail" do
    doc = KYAML.parse_doc(<<-YAML)
      {
        name: web, # service
        # defaults
      }
      YAML

    root = [] of String | Int32
    orig = doc.comments
    orig.map(&.text).should eq([" service", " defaults"])

    doc.append(root, {:replicas => 3, :port => 80}).should be_true
    doc.root.as_h.keys.should eq(%w[name replicas port])
    doc.comments.should eq(orig)

    expected = <<-KYAML
      ---
      {
        name: "web", # service
        replicas: 3,
        port: 80,
        # defaults
      }

      KYAML

    doc.to_kyaml.should eq(expected)
    KYAML.emit_doc(doc).should eq(expected)

    reparsed = KYAML.parse_doc(expected, strict: true)
    reparsed.root.should eq(doc.root)
    reparsed.root.as_h.keys.should eq(%w[name replicas port])
    reparsed.to_kyaml.should eq(expected)

    reparsed.delete({"name"}).should be_true
    reparsed.delete({"port"}).should be_true
    reparsed.comments.map(&.text).should eq([" defaults"])

    reparsed.to_kyaml.should eq(<<-KYAML)
      ---
      {
        replicas: 3,
        # defaults
      }

      KYAML
  end

  it "keeps tails when appending to empty sequence or mapping collections" do
    doc = KYAML.parse_doc(<<-YAML)
      ports: [
        # reserved
      ]
      labels: {
        # custom
      }
      YAML

    orig = doc.comments

    doc.append({"ports"}, 80).should be_true
    doc.append({"labels"}, {"app" => "web"}).should be_true

    doc.comments.should eq(orig)

    expected = <<-KYAML
      ---
      {
        ports: [
          80,
          # reserved
        ],
        labels: {
          app: "web",
          # custom
        },
      }

      KYAML

    doc.to_kyaml.should eq(expected)

    reparsed = KYAML.parse_doc(expected, strict: true)

    reparsed.delete({"ports", 0}).should be_true
    reparsed.delete({"labels", "app"}).should be_true

    reparsed.comments.map(&.text).should eq([" reserved", " custom"])
    reparsed.root.should eq(KYAML.parse("{ports: [], labels: {}}"))
  end

  it "isolates both destinations from subsequent changes to a nested payload" do
    doc = KYAML.parse_doc("[{items: [], config: {}}]")
    ports = [80, 443]
    payload = {"ports" => ports}

    doc.append({0, "items"}, payload).should be_true
    doc.append({0, "config"}, payload).should be_true

    ports.clear
    payload.clear

    doc.root.should eq(KYAML.parse(<<-YAML))
      [{
        items: [{
          ports: [80, 443]}],
        config: {
          ports: [80, 443]}
      }]
      YAML

    doc.set({0, "items", 0, "ports", 0}, 8080).should be_true
    doc.root[0]["config"]["ports"].should eq(KYAML.parse("[80, 443]"))
  end
end

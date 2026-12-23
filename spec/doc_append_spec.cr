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

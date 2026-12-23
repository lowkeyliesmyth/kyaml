require "./mutation_helpers_spec"

# Attempt a mutation against **doc** using **op** and **path**, passing in args that expose validation precedence against competing failure conditions.
private def attempt_edit(doc : KYAML::Doc, op : KYAML::MutationOperation, path : Indexable(String)) : Bool
  case op
  in .set?    then doc.set(path, {:ports => [80_u64, UInt64::MAX]})
  in .rename? then doc.rename(path, "name")
  in .delete? then doc.delete(path)
  in .append? then doc.append(path, UInt64::MAX)
  end
end

describe "validation and recovery across mapping edits" do
  KYAML::MutationOperation.values.each do |operation|
    it "checks the path, root, and editability in order for #{operation}" do
      root = KYAML.parse_doc("42 # trailing\n")
      before = mutation_snapshot(root)

      empty = if operation.append?
                scalar = expect_raises(KYAML::ExpectedContainerError) do
                  attempt_edit(root, operation, [] of String)
                end
                scalar.segment_index.should be_nil
                scalar.actual.should contain("scalar")
                scalar
              else
                expect_raises(KYAML::InvalidPathError) do
                  attempt_edit(root, operation, [] of String)
                end
              end

      empty.operation.should eq(operation)
      empty.path.should be_empty
      mutation_snapshot(root).should eq(before)

      blocked = expect_raises(KYAML::ExpectedMappingError) do
        attempt_edit(root, operation, ["name"])
      end

      blocked.operation.should eq(operation)
      blocked.path.should eq(["name"])
      blocked.segment_index.should be_nil
      blocked.actual.downcase.should contain("scalar")
      mutation_snapshot(root).should eq(before)

      doc = KYAML.parse_doc("name: old # lost\nname: web\n")
      original = mutation_snapshot(doc)
      final_key = operation.delete? ? "absent" : "name"

      [["missing", "child"], [final_key]].each do |path|
        error = expect_raises(KYAML::UnsupportedDocError) do
          attempt_edit(doc, operation, path)
        end

        error.operation.should eq(operation)
        error.path.should eq(path)
        error.reason.should eq(KYAML::UnsupportedDocReason::AmbiguousCommentOwner)
        error.source_line.should eq(1)
        error.source_column.should eq(11)

        mutation_snapshot(doc).should eq(original)
      end
    end

    it "reports the first blocked segment after a successful rename for #{operation}" do
      doc = KYAML.parse_doc("spec:\n  name: web # public\n  ports: [80, 443] # listeners\n")

      doc.rename(["spec"], "service").should be_true

      before = mutation_snapshot(doc)

      [{"name", "scalar"}, {"ports", "sequence"}].each do |key, kind|
        path = ["service", key, "missing", "child"]

        error = expect_raises(KYAML::ExpectedMappingError) do
          attempt_edit(doc, operation, path)
        end

        error.operation.should eq(operation)
        error.path.should eq(path)
        error.segment_index.should eq(1)
        error.actual.downcase.should contain(kind)

        mutation_snapshot(doc).should eq(before)
      end

      doc.rename({"service", "name"}, "title").should be_true
      doc.to_kyaml.should contain(%(title: "web", # public))
    end

    it "preserves ownership and clone isolation after expected and unexpected #{operation} failures" do
      doc = KYAML.parse_doc("spec:\n  name: web # public\n  old: blue # color\n  keep: stable # retain\n")

      doc.rename({"spec", "old"}, "tier").should be_true

      before = mutation_snapshot(doc)
      copy = doc.clone
      path = ["spec", "tier"]

      error = case operation
              in .set?
                invalid = expect_raises(KYAML::InvalidMutationValueError) do
                  attempt_edit(doc, operation, path)
                end

                invalid.value_path.should eq(["ports", 1])
                invalid.cause.should be_a(OverflowError)
                invalid
              in .rename?
                conflict = expect_raises(KYAML::RenameConflictError) do
                  attempt_edit(doc, operation, path)
                end

                conflict.new_key.should eq("name")
                conflict
              in .delete?
                path = ["spec", "absent", "tier"]

                missing = expect_raises(KYAML::MissingPathError) do
                  attempt_edit(doc, operation, path)
                end

                missing.segment_index.should eq(1)
                missing.key.should eq("absent")
                missing
              in .append?
                scalar = expect_raises(KYAML::ExpectedContainerError) do
                  attempt_edit(doc, operation, path)
                end
                scalar.segment_index.should eq(1)
                scalar.actual.should contain("scalar")
                scalar
              end

      error.operation.should eq(operation)
      error.path.should eq(path)

      mutation_snapshot(doc).should eq(before)
      mutation_snapshot(copy).should eq(before)

      failure = ArgumentError.new("path read failed")

      raised = expect_raises(ArgumentError) do
        attempt_edit(doc, operation, FailingMutationPath.new(failure))
      end

      raised.should be(failure)

      mutation_snapshot(doc).should eq(before)
      mutation_snapshot(copy).should eq(before)

      copy.delete({"spec", "tier"}).should be_true
      mutation_snapshot(doc).should eq(before)

      doc.rename({"spec", "tier"}, "color").should be_true

      doc.root["spec"].as_h.keys.should eq(%w[name color keep])

      doc.to_kyaml.should eq(<<-KYAML)
        ---
        {
          spec: {
            name: "web", # public
            color: "blue", # color
            keep: "stable", # retain
          },
        }

        KYAML

      copy.root["spec"].as_h.keys.should eq(%w[name keep])
      copy.comments.map(&.text).should eq([" public", " retain"])
    end
  end
end

describe "op-specific checks on a non-editable mapping" do
  it "rejects equal replacement, conflicting rename, missing source, and missing target deletion before inspecting the target" do
    doc = KYAML.parse_doc("name: web\ntitle: api\nitems:\n  [ # misplaced\n  ]\n")
    before = mutation_snapshot(doc)

    attempts = [
      {KYAML::MutationOperation::Set, "name", -> { doc.set(["name"], "web") }},
      {KYAML::MutationOperation::Rename, "name", -> { doc.rename(["name"], "title") }},
      {KYAML::MutationOperation::Rename, "absent", -> { doc.rename(["absent"], "new") }},
      {KYAML::MutationOperation::Delete, "absent", -> { doc.delete(["absent"]) }},
    ]

    attempts.each do |operation, key, attempt|
      error = expect_raises(KYAML::UnsupportedDocError) { attempt.call }

      error.operation.should eq(operation)
      error.path.should eq([key])
      error.reason.should eq(KYAML::UnsupportedDocReason::UnsupportedCommentPlacement)
      error.source_line.should eq(4)
      error.source_column.should eq(5)

      mutation_snapshot(doc).should eq(before)
    end
  end
end

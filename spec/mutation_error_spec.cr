require "./spec_helper"

describe KYAML::MutationOperation do
  it "lists the supported managed operations" do
    KYAML::MutationOperation.names.sort.should eq([
      "Append",
      "Delete",
      "Rename",
      "Set",
    ])
  end
end

describe KYAML::UnsupportedDocReason do
  it "names the three reasons a doc can be unsupported" do
    KYAML::UnsupportedDocReason.names.sort.should eq([
      "AmbiguousCommentOwner",
      "MissingCommentSource",
      "UnsupportedCommentPlacement",
    ])
  end
end

describe KYAML::MutationError do
  it "keeps its own copy of the path when the caller changes the original" do
    path = ["metadata", "a.b", "a/b", "", "Name"]
    error = KYAML::MutationError.new(
      KYAML::MutationOperation::Set,
      path,
      "mutation failed"
    )

    error.operation.should eq(KYAML::MutationOperation::Set)
    error.path.should eq(path)
    error.path.should_not be(path)

    path[0] = "changed"
    path << "later"

    error.path.should eq(["metadata", "a.b", "a/b", "", "Name"])
  end

  it "accepts an Indexable type path over just Arrays" do
    error = KYAML::MutationError.new(
      KYAML::MutationOperation::Rename,
      {"spec", "name"},
      "mutation failed"
    )

    error.path.should eq(["spec", "name"])
  end

  it "keeps an empty path separate from the caller's list" do
    path = [] of String
    error = KYAML::MutationError.new(
      KYAML::MutationOperation::Delete,
      path,
      "mutation failed"
    )

    path << "later"

    error.path.should be_empty
    error.path.should_not be(path)
  end

  it "keeps the original exception as the cause and is caught as a KYAML error" do
    cause = Exception.new("originating failure point")
    error = KYAML::MutationError.new(
      KYAML::MutationOperation::Set,
      ["name"],
      "mutation failed",
      cause
    )

    raised = expect_raises(KYAML::Error) do
      raise error
    end

    raised.should be(error)
    error.cause.should be(cause)
    error.message.should eq("mutation failed")
  end

  it "has no cause when no original exception is given" do
    error = KYAML::MutationError.new(
      KYAML::MutationOperation::Delete,
      ["name"],
      "mutation failed"
    )

    error.cause.should be_nil
  end
end

describe KYAML::UnsupportedDocError do
  it "keeps the operation, path, reason, and source line and column it was given" do
    error = KYAML::UnsupportedDocError.new(
      KYAML::MutationOperation::Rename,
      ["spec", "name"],
      KYAML::UnsupportedDocReason::MissingCommentSource,
      source_line: 4,
      source_column: 20,
    )

    error.operation.should eq(KYAML::MutationOperation::Rename)
    error.path.should eq(["spec", "name"])
    error.reason.should be_a(KYAML::UnsupportedDocReason)
    error.reason.should eq(KYAML::UnsupportedDocReason::MissingCommentSource)
    error.source_line.should eq(4)
    error.source_column.should eq(20)
  end

  it "leaves the source line and column empty when they are not given" do
    error = KYAML::UnsupportedDocError.new(
      KYAML::MutationOperation::Set,
      ["name"],
      KYAML::UnsupportedDocReason::AmbiguousCommentOwner
    )

    error.source_line.should be_nil
    error.source_column.should be_nil
  end

  it "keeps its own copy of the path when the caller clears the original" do
    path = ["name", "foobar"]
    error = KYAML::UnsupportedDocError.new(
      KYAML::MutationOperation::Delete,
      path,
      KYAML::UnsupportedDocReason::UnsupportedCommentPlacement,
    )

    path.clear

    error.path.should eq(["name", "foobar"])
    error.path.should_not be(path)
  end

  it "can be caught as a MutationError" do
    error = KYAML::UnsupportedDocError.new(
      KYAML::MutationOperation::Delete,
      ["name"],
      KYAML::UnsupportedDocReason::UnsupportedCommentPlacement,
    )

    raised = expect_raises(KYAML::MutationError) do
      raise error
    end

    raised.should be(error)
    raised.operation.should eq(KYAML::MutationOperation::Delete)
    raised.path.should eq(["name"])
  end
end

describe KYAML::InvalidPathError do
  it "reports that the path is empty when setting a value" do
    error = KYAML::InvalidPathError.new(KYAML::MutationOperation::Set, [] of String)

    error.operation.should eq(KYAML::MutationOperation::Set)
    error.path.should be_empty
  end
end

describe KYAML::MissingPathError do
  it "keeps the missing key and its position after the original path is cleared" do
    path = ["spec", "ports", "name"]
    error = KYAML::MissingPathError.new(KYAML::MutationOperation::Set, path, 1, path[1])
    path.clear

    error.path.should eq(["spec", "ports", "name"])
    error.segment_index.should eq(1)
    error.key.should eq("ports")
  end
end

describe KYAML::ExpectedMappingError do
  it "shows whether a list was found at the top level or under the first key in the path" do
    operation = KYAML::MutationOperation::Set
    root = KYAML::ExpectedMappingError.new(operation, {"name"}, nil, "sequence")
    inside = KYAML::ExpectedMappingError.new(operation, {"items", "name"}, 0, "sequence")

    root.segment_index.should be_nil
    inside.segment_index.should eq(0)
    inside.actual.should eq("sequence")
  end
end

describe KYAML::InvalidMutationValueError do
  it "keeps both paths and the original error when part of the new value is invalid" do
    path = ["spec", 0, "0"]
    value_path = ["ports", 1] of String | Int32
    cause = OverflowError.new
    error = KYAML::InvalidMutationValueError.new(
      KYAML::MutationOperation::Set,
      path,
      value_path,
      "Integer out of range",
      cause,
    )
    path.clear
    value_path.clear

    error.path.should eq(["spec", 0, "0"])
    error.value_path.should eq(["ports", 1])
    error.cause.should be(cause)
  end
end

describe KYAML::ExpectedSequenceError do
  it "identifies the root or the segment that selected the wrong container" do
    op = KYAML::MutationOperation::Set
    root = KYAML::ExpectedSequenceError.new(op, [0], nil, "mapping")
    nested = KYAML::ExpectedSequenceError.new(op, {"ports", 3}, 0, "mapping")

    root.segment_index.should be_nil
    root.path.should eq([0])

    nested.segment_index.should eq(0)
    nested.actual.should eq("mapping")
    nested.path.should eq(["ports", 3])
  end
end

describe KYAML::InvalidSequenceIndexError do
  # Cover these cases
  # - negative index
  # - zero index on an empty sequence
  # - index overflow
  it "reports the failing segment, requested index, and sequence length" do
    [{-1, 2}, {0, 0}, {2, 2}].each do |index, length|
      path = ["ports", index, "name"]
      error = KYAML::InvalidSequenceIndexError.new(KYAML::MutationOperation::Set, path, 1, index, length)
      path.clear

      error.operation.should eq(KYAML::MutationOperation::Set)
      error.path.should eq(["ports", index, "name"])
      error.segment_index.should eq(1)
      error.index.should eq(index)
      error.sequence_length.should eq(length)
    end
  end
end

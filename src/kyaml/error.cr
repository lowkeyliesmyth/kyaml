require "yaml"

module KYAML
  # Rescue KYAML errors as a group.
  class Error < Exception
  end

  # Report incompatible type access on a `KYAML::Any`.
  class TypeError < Error
    getter expected : String
    getter actual : String

    def initialize(@expected : String, @actual : String)
      super("Expected #{expected}, got #{actual}")
    end
  end

  # Report a K/YAML parsing failure.
  class ParseError < Error
    getter line : Int32?
    getter column : Int32?

    # Append the source **line** to **message** when supplied, and include **column** only when both are supplied.
    def initialize(message : String, @line : Int32? = nil, @column : Int32? = nil)
      location = if line && column
                   " at line #{line}, column #{column}"
                 elsif line
                   " at line #{line}"
                 else
                   ""
                 end
      super("#{message}#{location}")
    end

    # Wrap **exception** to preserve its message formatting and source location but allow for overriding the message content.
    def initialize(exception : YAML::ParseException)
      @line = exception.line_number
      @column = exception.column_number
      super(exception.message || "YAML parse error at line #{@line}, column #{@column}")
    end
  end

  # Report a KYAML emission failure.
  class EmitError < Error
  end

  # Report a non-scalar mapping key as invalid KYAML.
  class NonStringKeyError < ParseError
  end

  # Rescue strict-mode validation failures without handling each violation separately.
  class StrictError < ParseError
  end

  # Report a disallowed block-style collection or a literal (`|`) or folded (`>`) scalar in strict mode.
  class BlockStyleError < StrictError
  end

  # Report a disallowed `&anchor` in strict mode.
  class AnchorError < StrictError
  end

  # Report a disallowed `*alias` in strict mode.
  class AliasError < StrictError
  end

  # Report a disallowed explicit YAML tag in strict mode.
  class ExplicitTagError < StrictError
  end

  # Identify the managed mutation that failed.
  enum MutationOperation
    # Insert a mapping entry or replace an existing value.
    Set
    # Rename a mapping entry.
    Rename
    # Delete a mapping entry or sequence element.
    Delete
    # Append a new sequence element or mapping entries to the end of the target collection.
    Append
  end

  # Explain why this doc is not approved for managed mutations.
  enum UnsupportedDocReason
    # No source information is available to establish comment ownership.
    MissingCommentSource
    # A comment can't unambiguously be assigned a single owner
    AmbiguousCommentOwner
    # A comment is in a location that managed edits aren't supported.
    UnsupportedCommentPlacement
  end

  # Report a failed managed document mutation.
  class MutationError < Error
    # Return the failed operation.
    getter operation : MutationOperation
    # Return the stored copy of the mutation path.
    #
    # String segments are mapping keys. Int32 segments are zero-based sequence indices.
    getter path : Array(String | Int32)

    # Record **operation** and copy **path**, preserving **message** and the optional originating **cause**.
    def initialize(
      @operation : MutationOperation,
      path : Indexable(String | Int32),
      message : String,
      cause : Exception? = nil,
    )
      @path = Array(String | Int32).new(path.size) do |index|
        path[index]
      end
      super(message, cause)
    end
  end

  # Raise when you can't rename an entry to a key that another entry in the same mapping already uses.
  class RenameConflictError < MutationError
    # Return the requested destination key.
    getter new_key : String

    # Record the source **path** and conflicting destination **new_key**.
    def initialize(path : Indexable(String), @new_key : String)
      super(MutationOperation::Rename, path, "Mapping already contains key #{@new_key.inspect}")
    end
  end

  # Raised when the `append` op selects an unsupported scalar destination instead of a mapping or sequence collection type.
  class ExpectedContainerError < MutationError
    # Return the index of the path segment that incorrectly selected the scalar, or `nil` when the root itself is scalar.
    getter segment_index : Int32?

    # Return the kind of value that was actually found.
    getter actual : String

    # Record the destination **path**, the selecting **segment_index**, and **actual** kind of value that was found at the target.
    def initialize(path : Indexable(String | Int32), @segment_index : Int32?, @actual : String)
      super(MutationOperation::Append, path, "Expected a container mapping or sequence, found #{@actual}")
    end
  end

  # Raised when the post-normalized to-be-appended key already exists and would create a conflict in the destination mapping.
  class AppendConflictError < MutationError
    # Return the conflicting normalized key.
    getter key : String

    # Record the destination **path** and conflicting normalized **key**.
    def initialize(path : Indexable(String | Int32), @key : String)
      super(MutationOperation::Append, path, "Target mapping already contains #{key.inspect}")
    end
  end

  # Raised when a mutation op receives an empty path with no segments.
  class InvalidPathError < MutationError
    def initialize(operation : MutationOperation, path : Indexable(String | Int32))
      super(operation, path, "Mutation requires at least one path segment")
    end
  end

  # Raised when the required **key** is missing at **segment_index** in the mutation **path** when applying **operation**.
  class MissingPathError < MutationError
    getter segment_index : Int32
    getter key : String

    def initialize(
      operation : MutationOperation,
      path : Indexable(String | Int32),
      @segment_index : Int32,
      @key : String,
    )
      super(operation, path, "Missing key #{@key.inspect} at path segment #{@segment_index}")
    end
  end

  # Raised when traversal requires a mapping but instead gets a value of kind **actual**.
  # A nil **segment_index** identifies the doc root. Otherwise identifies the segment that selected the value.
  class ExpectedMappingError < MutationError
    # Return the position of the segment that selected the unexpected value. Or nil for the root.
    getter segment_index : Int32?

    # Return the kind of value actually received.
    getter actual : String

    def initialize(
      operation : MutationOperation,
      path : Indexable(String | Int32),
      @segment_index : Int32?,
      @actual : String,
    )
      location = @segment_index.nil? ? "root" : "path segment #{@segment_index}"
      super(operation, path, "Expected a mapping at #{location}, found #{@actual}")
    end
  end

  # Raised when traversal requires a sequence but instead gets a value of kind **actual**.
  # A nil **segment_index** identifies the doc root. Otherwise identifies the segment that selected the value.
  class ExpectedSequenceError < MutationError
    # Return the position of the segment that selected the unexpected value. Or nil for the root.
    getter segment_index : Int32?

    # Return the kind of value actually received.
    getter actual : String

    def initialize(
      operation : MutationOperation,
      path : Indexable(String | Int32),
      @segment_index : Int32?,
      @actual : String,
    )
      location = @segment_index.nil? ? "root" : "path segment #{@segment_index}"
      super(operation, path, "Expected a sequence at #{location}, found #{@actual}")
    end
  end

  # Raised when a sequence index is negative or outside the bounds of the existing sequence.
  class InvalidSequenceIndexError < MutationError
    # Return the zero-based position of the invalid index in the mutation path.
    getter segment_index : Int32

    # Return the requested sequence index.
    getter index : Int32

    # Return the number of elements in the sequence.
    getter sequence_length : Int32

    def initialize(
      op : MutationOperation,
      path : Indexable(String | Int32),
      @segment_index : Int32,
      @index : Int32,
      @sequence_length : Int32,
    )
      super(op, path, "Invalid index #{@index} at path segment #{@segment_index} for sequence with length #{@sequence_length}")
    end
  end

  # Raised when a value proposed at **value_path** for a mutation is invalid.
  # The value path points to the invalid part. If the path is empty, the proposed value itself is invalid.
  class InvalidMutationValueError < MutationError
    # Return the path from the root of the proposed value to the invalid part. Strings are normalized mapping keys and integers are zero-based sequence indices.
    # A collision identifies the conflicting normalized key, and a cycle identifies the repeated reference.
    # An empty path identifies the proposed value directly.
    getter value_path : Array(String | Int32)

    def initialize(
      operation : MutationOperation,
      path : Indexable(String | Int32),
      value_path : Indexable(String | Int32),
      message : String,
      cause : Exception? = nil,
    )
      @value_path = Array(String | Int32).new(value_path.size) { |idx| value_path[idx] }
      super(operation, path, message, cause)
    end
  end

  # Report a managed mutation attempt on a non-editable document.
  class UnsupportedDocError < MutationError
    # Return the primary reason editing is unsupported.
    getter reason : UnsupportedDocReason
    # Return the one-based source line of the problem, if known.
    getter source_line : Int32?
    # Return the one-based source column of the problem, if known.
    getter source_column : Int32?

    # Record the rejected **operation** and **reason**, copying **path**. Use **source_line** and **source_column** to locate the problem.
    def initialize(
      operation : MutationOperation,
      path : Indexable(String | Int32),
      @reason : UnsupportedDocReason,
      *,
      @source_line : Int32? = nil,
      @source_column : Int32? = nil,
    )
      super(operation, path, "Doc does not support #{operation} mutation: #{@reason}")
    end
  end
end

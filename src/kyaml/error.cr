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
    # Insert or replace a mapping entry.
    Set
    # Rename a mapping entry.
    Rename
    # Delete a mapping entry.
    Delete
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
    # Return the stored copy of the mapping path.
    getter path : Array(String)

    # Record **operation** and copy **path**, preserving **message** and the optional originating **cause**.
    def initialize(
      @operation : MutationOperation,
      path : Indexable(String),
      message : String,
      cause : Exception? = nil,
    )
      @path = Array(String).new(path.size) do |index|
        path[index]
      end
      super(message, cause)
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
      path : Indexable(String),
      @reason : UnsupportedDocReason,
      *,
      @source_line : Int32? = nil,
      @source_column : Int32? = nil,
    )
      super(operation, path, "Doc does not support #{operation} mutation: #{@reason}")
    end
  end
end

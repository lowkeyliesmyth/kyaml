require "yaml"
require "./any"
require "./comment"
require "./error"
require "./importer"
require "./owned"

module KYAML
  # A KYAML doc that owns its values and comments.
  #
  # Assignment shares the same document. Equality and hashing use object identity. Use `#clone` for an independent copy.
  #
  # `#root` and `#comments` return detached isolated snapshots. Snapshots are not linked so changing a snapshot does not change the original doc, and later edits do not update earlier snapshots.
  #
  # Edit mapping entries with `#set`, `#rename`, and `#delete`. Edits must be serialized and must not run concurrently with emission.

  class Doc
    # Keep the complete  comment snapshot and first diagnostic location for a non-editabled doc.
    private record Rejection,
      comments : Array(KYAML::Comment),
      reason : UnsupportedDocReason,
      line : Int32,
      column : Int32

    protected getter tree : Owned::Tree
    @rejection : Rejection?

    # Copy **root** and **comments**.
    #
    # A nonempty comment list makes the doc uneditable because the constructor has no source information to establish ownership.
    # `#comments` returns the supplied comments in their original order. Emission omits them.

    def initialize(root : KYAML::Any, comments : Array(KYAML::Comment))
      @tree = Owned::Tree.from_any(root)

      if first = comments.first?
        @rejection = Rejection.new(
          comments.dup,
          UnsupportedDocReason::MissingCommentSource,
          first.line,
          first.column
        )
      end
    end

    # Adopt an independently owned **tree** and optional **rejection**.
    # :nodoc:
    protected def initialize(@tree : Owned::Tree, @rejection : Rejection?)
    end

    # Import **root** and assign **comments** using the actual **source_lines** extracted from **yaml_doc** as reference context.
    #
    # Return a non-editable doc if the import is unsupported.
    # :nodoc:
    protected def self.from_parsed(
      root : KYAML::Any,
      comments : Array(KYAML::Comment),
      yaml_doc : YAML::Nodes::Document,
      source_lines : Array(String),
    ) : Doc
      case result = Importer.import(root, comments, yaml_doc, source_lines)
      in Owned::Tree
        new(result, nil)
      in Importer::Rejected
        rejection = Rejection.new(comments, result.reason, result.line, result.column)
        new(result.tree, rejection)
      end
    end

    # Return a fresh detached root snapshot with isolated nested containers. Repeated calls return fresh isolated snapshots.
    def root : KYAML::Any
      @tree.to_any
    end

    # Return an independent array of comments.
    #
    # Comments in editable docs are listed in output order. Non-editable documents list all comments in source or caller-supplied order, and will include comments omitted from output.
    def comments : Array(KYAML::Comment)
      @rejection.try(&.comments.dup) || @tree.comments
    end

    # Create an isolated deep-copy of the value tree and original comment snapshot with associated diagnostic when editing is not supported. No mutable state is shared.
    def clone : Doc
      rejection = @rejection.try { |rej| rej.copy_with(comments: rej.comments.dup) }
      Doc.new(@tree.clone, rejection)
    end

    # Emit this doc as KYAML to **io**.
    def to_kyaml(io : IO) : Nil
      KYAML.emit_doc(self, io)
    end

    # Emit this doc as KYAML and return the resulting string.
    def to_kyaml : String
      KYAML.emit_doc(self)
    end

    # Copy the string-only **path** for mutation **op** and resolve its parent mapping.
    private def mutation_target(op : MutationOperation, path : Indexable(String)) : Tuple(Array(String), Owned::Mapping)
      keys = Array(String).new(path.size) { |idx| path[idx] }
      {keys, mutation_parent(op, keys).as(Owned::Mapping)}
    end

    # Resolve the parent container of the final segment in the copied **path** for mutation **op**.
    #
    # Every intermediate value must already exist. A final mapping key can be absent, but a final sequence index must already exist.
    private def mutation_parent(op : MutationOperation, path : Indexable(String | Int32)) : Owned::Node
      raise InvalidPathError.new(op, path) if path.empty?

      node = @tree.root
      idx = 0

      loop do
        segment = path[idx]
        require_container(node, op, path, idx)
        require_editable(op, path) if idx.zero?

        if segment.is_a?(String)
          return node if idx == path.size - 1

          entry = node.as(Owned::Mapping)[segment]? || raise MissingPathError.new(op, path, idx, segment)
          node = entry.value
        else
          elems = node.as(Owned::Sequence).elements

          if segment < 0 || segment >= elems.size
            raise InvalidSequenceIndexError.new(op, path, idx, segment, elems.size)
          end

          return node if idx == path.size - 1

          node = elems[segment].value
        end

        idx += 1
      end
    end

    # Check that **node** supports the segment at **idx** in **path**.
    # Report the segment that selected the unexpected container, or nil for the root.
    def require_container(
      node : Owned::Node,
      op : MutationOperation,
      path : Indexable(String | Int32),
      idx : Int32,
    ) : Nil
      location = idx.zero? ? nil : idx - 1

      if path[idx].is_a?(String)
        return if node.is_a?(Owned::Mapping)

        actual = node.is_a?(Owned::Scalar) ? "scalar (#{node.raw.class})" : "sequence"
        raise ExpectedMappingError.new(op, path, location, actual)
      else
        return if node.is_a?(Owned::Sequence)

        actual = node.is_a?(Owned::Scalar) ? "scalar (#{node.raw.class})" : "mapping"
        raise ExpectedSequenceError.new(op, path, location, actual)
      end
    end

    # Confirm that this doc is editable. Raise the stored rejection diagnostic for **op** at **path** when the doc is uneditable.
    def require_editable(op : MutationOperation, path : Indexable(String | Int32)) : Nil
      return unless rejection = @rejection

      raise UnsupportedDocError.new(
        op,
        path,
        rejection.reason,
        source_line: rejection.line,
        source_column: rejection.column,
      )
    end

    # Check and return **node** if it is a mapping.  Otherwise raise.
    # Mutation **op**, path **keys**, and path position **index** are used for error diagnostics.
    private def require_mapping(
      node : Owned::Node,
      op : MutationOperation,
      keys : Array(String),
      index : Int32?,
    ) : Owned::Mapping
      return node if node.is_a?(Owned::Mapping)

      actual = node.is_a?(Owned::Scalar) ? "scalar (#{node.raw.class})" : "sequence"
      raise ExpectedMappingError.new(op, keys, index, actual)
    end

    # Shallow-copy the source doc. Keep shallow copying private to avoid allowing mutable state sharing.
    #
    # Use `#clone` instead.
    private def dup : Doc
      super
    end
  end
end

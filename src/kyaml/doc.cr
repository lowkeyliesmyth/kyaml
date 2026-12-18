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

    # Copy and validate **path** for mutation **op**, returning both the copied keys and their existing parent mapping.
    #
    # Raise before inspecting the destination entry if the path is empty, the doc is non-editable, or traversal fails.
    private def mutation_target(op : MutationOperation, path : Indexable(String)) : Tuple(Array(String), Owned::Mapping)
      keys = Array(String).new(path.size) { |idx| path[idx] }
      raise InvalidPathError.new(op, keys) if keys.empty?

      {keys, mutation_parent(op, keys)}
    end

    # Return the existing mapping that would contain the last key in **keys**.
    # Validate the root before checking editability, labeling the mutation **op** in any raised errors.
    private def mutation_parent(op : MutationOperation, keys : Array(String)) : Owned::Mapping
      parent = require_mapping(@tree.root, op, keys, nil)

      if rejection = @rejection
        raise UnsupportedDocError.new(
          op,
          keys,
          rejection.reason,
          source_line: rejection.line,
          source_column: rejection.column,
        )
      end

      (keys.size - 1).times do |idx|
        key = keys[idx]
        entry = parent[key]? || raise MissingPathError.new(op, keys, idx, key)
        parent = require_mapping(entry.value, op, keys, idx)
      end

      parent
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

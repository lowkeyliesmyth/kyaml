require "yaml"
require "./any"
require "./comment"
require "./error"
require "./importer"
require "./owned"
require "./source_clone"

module KYAML
  # A KYAML doc that owns its values and comments.
  #
  # Assignment shares the same document. Equality and hashing use object identity. Use `#clone` for an independent copy.
  #
  # `#root` and `#comments` return detached isolated snapshots. Snapshots are not linked so changing a snapshot does not change the original doc, and later edits do not update earlier snapshots.
  #
  # Edit mapping entries with `#set`, `#rename`, and `#delete`. Edits must be serialized and must not run concurrently with emission.

  class Doc
    # Store the root value, comments, source nodes, and diagnostic info for a non-editable document.
    # :nodoc:
    class LegacyState
      protected getter root : KYAML::Any
      protected getter comments : Array(KYAML::Comment)
      protected getter yaml_doc : YAML::Nodes::Document?
      protected getter reason : UnsupportedDocReason
      protected getter source_line : Int32?
      protected getter source_column : Int32?

      def initialize(
        @root : KYAML::Any,
        @comments : Array(KYAML::Comment),
        @yaml_doc : YAML::Nodes::Document?,
        @reason : UnsupportedDocReason,
        @source_line : Int32? = nil,
        @source_column : Int32? = nil,
      )
      end

      # Copy values, comments, source nodes, and diagnostics.
      def clone : LegacyState
        LegacyState.new(
          @root.clone,
          @comments.dup,
          @yaml_doc.try { |source| SourceClone.clone(source) },
          @reason,
          @source_line,
          @source_column,
        )
      end
    end

    @state : Owned::Tree | LegacyState

    # Initialize a new Doc that owns copies of **root** and **comments**. Nonempty comments make the document non-editable and are omitted from output.
    def initialize(root : KYAML::Any, comments : Array(KYAML::Comment))
      if comments.empty?
        @state = Owned::Tree.from_any(root)
      else
        first = comments.first
        @state = LegacyState.new(
          root.clone,
          comments.dup,
          nil,
          UnsupportedDocReason::MissingCommentSource,
          first.line,
          first.column
        )
      end
    end

    # Adopt **state** without copying it.
    # :nodoc:
    protected def initialize(@state : Owned::Tree | LegacyState)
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
      when Owned::Tree
        new(result)
      when Importer::Rejected
        new(LegacyState.new(
          root,
          comments,
          yaml_doc,
          result.reason,
          result.line,
          result.column
        ))
      else
        raise ArgumentError.new("Unexpected doc import result")
      end
    end

    # :nodoc:
    protected def state : Owned::Tree | LegacyState
      @state
    end

    # Return a fresh detached root snapshot with isolated nested containers. Repeated calls return fresh isolated snapshots.
    def root : KYAML::Any
      case state = @state
      when Owned::Tree
        state.to_any
      else
        state.root.clone
      end
    end

    # Return an independent array of comments.
    #
    # Comments in editable docs are listed in output order. Non-editable documents list all comments in source or caller-supplied order, and will include comments omitted from output.
    def comments : Array(KYAML::Comment)
      case state = @state
      when Owned::Tree
        state.comments
      else
        state.comments.dup
      end
    end

    # Create an isolated copy of the doc preserving values, order, comments, source metadata, and editability. No mutable state is shared.
    def clone : Doc
      Doc.new(@state.clone)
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
      parent = case state = @state
               in LegacyState
                 raw = state.root.raw
                 unless raw.is_a?(Hash)
                   actual = raw.is_a?(Array) ? "sequence" : "scalar (#{raw.class})"
                   raise ExpectedMappingError.new(op, keys, nil, actual)
                 end

                 raise UnsupportedDocError.new(
                   op,
                   keys,
                   state.reason,
                   source_line: state.source_line,
                   source_column: state.source_column,
                 )
               in Owned::Tree
                 require_mapping(state.root, op, keys, nil)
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

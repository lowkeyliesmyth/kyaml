require "./doc"
require "./scalar"
require "./doc_set_value"

module KYAML
  class Doc
    # Insert or replace **value** at the mapping entry identified by **path**.
    #
    # Accepts supported scalars, `KYAML::Any`, and recursively nested arrays and hashes. The provided value is normalized and copied before actually applying to the doc. Empty strings, dots, and slashes are valid key content. Missing intermediate mappings are not auto-created.
    #
    # Return true when a new entry is successfully appended or when an existing value is updated. Replacement preserves the entry's position and comments and discards the old value subtree and its comments.
    # Return false when the normalized value is deeply equal. Mapping equality ignores entry order.
    #
    # Raise on an empty path, missing intermediate key, or if the path's parent isn't a mapping.
    #
    # Failed operations leave the doc unchanged. Callers must serialize mutations and emission on the same doc.
    #
    # ```
    # doc = KYAML.parse_doc("{spec: {replicas: 1}}")
    # doc.set({"spec", "replicas"}, 3)   # => true
    # doc.set({"spec", "replicas"}, 3)   # => false
    # doc.set({"spec", "enabled"}, true) # => true
    # doc.root["spec"]["replicas"].as_i  # => 3
    # ```
    def set(path : Indexable(String), value) : Bool
      keys = Array(String).new(path.size) { |idx| path[idx] }
      op = MutationOperation::Set
      raise InvalidPathError.new(op, keys) if keys.empty?

      parent = mutation_parent(op, keys)
      prepared = SetValue.new(keys).build(value)
      key = keys.last

      if entry = parent[key]?
        return false if entry.value.to_any == prepared

        entry.value = Owned::Tree.from_any(prepared).root
      else
        # Check that the emitter can write the new key before publishing its entry.
        Scalar.key(IO::Memory.new, key)
        node = Owned::Tree.from_any(prepared).root
        parent.entries = parent.entries + [Owned::Entry.new(key, node)]
      end
      true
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
  end
end

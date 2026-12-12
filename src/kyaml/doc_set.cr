require "./doc"
require "./scalar"
require "./to_kyaml"

module KYAML
  class Doc
    # Insert or replace the scalar **value** at the mapping keys in **path**.
    #
    # Return true for a successful insertion or replacement. Return false if the normalized value is equal and thus setting is a no-op.
    def set(path : Indexable(String), value : Bool | Int | Float | String | Symbol | Char?) : Bool
      keys = Array(String).new(path.size) { |idx| path[idx] }
      op = MutationOperation::Set
      raise InvalidPathError.new(op, keys) if keys.empty?

      parent = mutation_parent(op, keys)
      prepared = prepare_scalar(keys, value)
      key = keys.last

      if entry = parent[key]?
        old = entry.value
        return false if old.is_a?(Owned::Scalar) && old.to_any == prepared.to_any

        entry.value = prepared
      else
        # check that the emitter can write the new key before publishing the entry.
        Scalar.key(IO::Memory.new, key)
        parent.entries = parent.entries + [Owned::Entry.new(key, prepared)]
      end
      true
    end

    # Return the existing mapping that would contain the last key in **keys**.
    # Validate the root before checking editability, using **op** to label the mutation in any raised errors.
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

    # Normalize a scalar **value** to verify that the emitter can write it as valid utf8. The dest mapping path **keys** are passed in for error diagnostics.
    private def prepare_scalar(keys : Array(String), value) : Owned::Scalar
      raw = KYAML.normalize(value).as(Owned::Leaf)
      if raw.is_a?(String) && !raw.valid_encoding?
        raise InvalidMutationValueError.new(
          MutationOperation::Set,
          keys,
          Array(String | Int32).new,
          "String is not valid UTF8"
        )
      end

      Scalar.float(IO::Memory.new, raw) if raw.is_a?(Float64)
      Owned::Scalar.new(raw)
    rescue ex : OverflowError | EmitError
      raise InvalidMutationValueError.new(
        MutationOperation::Set,
        keys,
        Array(String | Int32).new,
        ex.message || "Invalid scalar",
        cause: ex
      )
    end
  end
end

require "./doc"
require "./scalar"
require "./doc_mutation_value"

module KYAML
  class Doc
    # Insert or replace a mapping entry or an existing sequence element at **path** with a normalized **value**.
    #
    # A string segment selects a literal, case-sensitive mapping key.
    # An Int32 segment selects a zero-based sequence index.
    # Missing intermediate containers aren't autocreated and must exist already. But a final mapping key can be new.
    #
    # Supported values can be scalars, `KYAML::Any`, and recursively nested arrays and hashes.
    #
    # Return true when a new entry is successfully appended or when an existing value is updated. The target entry or element's position and direct owned comments are preserved, but any comments belonging to a replaced value subtree are discarded.
    # Return false when the normalized value is equal to the current target, preserving the existing order and comments.
    #
    # Raise `InvalidPathError` for an empty path or `MissingPathError` for a missing intermediate key.
    # Raise `ExpectedMappingError` or `ExpectedSequenceError` for an incompatible container.
    # Raise `InvalidSequenceIndexError` for a negative or out-of-range index.
    # Raise `UnsupportedDocError` when the root kind is valid but the document is non-editable.
    # Raise `InvalidMutationValueError` when the proposed value fails validation.
    # Unsupported Crystal value types will fail at compile time.
    #
    # Failed ops are no-ops and leave the doc unmodified.
    # Callers must serialize mutations and must not edit and emit the same doc concurrently.
    #
    # ```
    # doc = KYAML.parse_doc("{ports: [{port: 80}]}")
    # doc.set({"ports", 0, "port"}, 443)    # => true
    # doc.set({"ports", 0, "port"}, 443)    # => false
    # doc.set({"ports", 0, "name"}, "web")  # => true
    # doc.set({"ports", 0}, {"port" => 80}) # => true
    # ```
    def set(path : Indexable(String | Int32), value) : Bool
      segments = Array(String | Int32).new(path.size) { |idx| path[idx] }
      op = MutationOperation::Set
      parent = mutation_parent(op, segments)
      prepared = MutationValue.new(op, segments).build(value)
      key = segments.last

      if key.is_a?(Int32)
        return replace_value(parent.as(Owned::Sequence).elements[key], prepared)
      end

      mapping = parent.as(Owned::Mapping)

      if entry = mapping[key]?
        return replace_value(entry, prepared)
      end

      # Check that the emitter can write the new key before publishing its entry.
      Scalar.key(IO::Memory.new, key)
      node = Owned::Tree.from_any(prepared).root
      mapping.entries = mapping.entries + [Owned::Entry.new(key, node)]
      true
    end

    # Replace the value of **owner** with **prepared** while still preserving the owner's identity and owned comments.
    #
    # Return false when normalized values are equal and would result in a no-op.
    private def replace_value(owner : Owned::Entry | Owned::Element, prepared : KYAML::Any) : Bool
      return false if owner.value.to_any == prepared

      owner.value = Owned::Tree.from_any(prepared).root
      true
    end
  end
end

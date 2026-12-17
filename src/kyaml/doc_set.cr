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
    # Raise `InvalidPathError` for an empty **path**, `MissingPathError` for a missing parent, or `ExpectedMappingError` if the root or a parent is not a mapping.
    # Raise `UnsupportedDocError` for a non-editable doc, before looking up keys or checking **value**.
    # Raise `InvalidMutationValueError` if **value** can't be normalized or emitted. E.g. because it contains a cycle or a non-finite float.
    # Unsupported Crystal value types fail at compile time.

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
      keys, parent = mutation_target(MutationOperation::Set, path)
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
  end
end

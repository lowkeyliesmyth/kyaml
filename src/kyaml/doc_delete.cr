require "./doc"

module KYAML
  class Doc
    # Delete the mapping entry identified by **path**.
    #
    # Path segments are literal, case-sensitive mapping key strings. Empty strings and path-like dots and slashes are valid key content.
    #
    # Return `true` when an existing entry is removed. Deletion also includes its value subtree, and all comments owned by the entry. All surviving entries remain in relative order and keep their comments.
    # Return `false` and no-op when the deletion path is valid but the final target key is missing so there's nothing to actually delete.
    #
    # Raise `InvalidPathError` for an empty path or `MissingPathError` for a missing intermediate key.
    # Raise `ExpectedMappingError` for a non-mapping root or intermediate value.
    # Raise `UnsupportedDocError` for a non-editable document even when the edit would otherwise return `false`.
    #
    # Failed ops are no-ops on the underlying doc. Callers must serialize mutations and emission against the same doc.
    #
    # ```
    # doc = KYAML.parse_doc("{metadata: {name: web}}")
    # doc.delete({"metadata", "name"}) # => true
    # doc.delete({"metadata", "name"}) # => false
    # doc.root["metadata"].as_h.empty? # => true
    # ```
    def delete(path : Indexable(String)) : Bool
      keys, parent = mutation_target(MutationOperation::Delete, path)
      key = keys.last
      entries = parent.entries
      # Deletion needs its position in the ordered entry array.
      index = entries.index { |entry| entry.key == key }
      return false unless index

      # Copy the entry array while still retaining the surviving entry objects and their comments.
      remaining = entries.dup
      remaining.delete_at(index)
      parent.entries = remaining
      true
    end
  end
end

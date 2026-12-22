require "./doc"

module KYAML
  class Doc
    # Delete the mapping entry or sequence element identified by **path**.
    #
    # Start at a mapping or sequence root. Each string targets a literal, case-sensitive mapping key.
    # Each `Int32` targets a sequence element by its current zero-based index.
    #
    # Return `true` when the target is deleted. Deletion also includes the targets' value subtree and owned comments. The relative order and comments attached to surviving entries are kept as-is.
    # Return `false` when the parent mapping exists but the final key is missing, so there's nothing to delete. Which is obviously a no-op.
    #
    # Deleting an element shifts later indices. Repeating an indexed deletion can remove a different element than initially targeted and should not be considered idempotent.
    #
    # Raise `InvalidPathError` for an empty path or `MissingPathError` for a missing intermediate key.
    # Raise `ExpectedMappingError` or `ExpectedSequenceError` when an incompatible container type is targeted for the delete op.
    # Raise `InvalidSequenceIndexError` for a negative or out-of-range index.
    # Raise `UnsupportedDocError` when the root kind is valid but the doc itself is uneditable.
    #
    # Failed ops are no-ops on the underlying doc. Callers must serialize edits and emission.
    #
    # ```
    # doc = KYAML.parse_doc("{ports: [{name: web, port: 80}, {port: 443}]}")
    # doc.delete({"ports", 0, "name"}) # => true
    # doc.delete({"ports", 0, "name"}) # => false
    # doc.delete({"ports", 0})         # => true
    # doc.delete({"ports", 0})         # => true
    # ```
    def delete(path : Indexable(String | Int32)) : Bool
      segments = Array(String | Int32).new(path.size) { |idx| path[idx] }
      parent = mutation_parent(MutationOperation::Delete, segments)
      key = segments.last

      if key.is_a?(Int32)
        sequence = parent.as(Owned::Sequence)
        remaining = sequence.elements.dup
        remaining.delete_at(key)
        sequence.elements = remaining
        return true
      end

      mapping = parent.as(Owned::Mapping)
      entries = mapping.entries
      # Deletion needs its position in the ordered entry array.
      idx = entries.index { |entry| entry.key == key }
      return false unless idx

      # Mutate a shallow copy so surviving entries don't get new identities.
      remaining = entries.dup
      remaining.delete_at(idx)
      mapping.entries = remaining
      true
    end
  end
end

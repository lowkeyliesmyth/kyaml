require "./doc"
require "./scalar"

module KYAML
  class Doc
    # Rename the existing mapping entry at **path** to **new_key**.
    #
    # Path segments and the destination key are literal, case-sensitive strings. Empty strings and path-like dots and slashes are valid key content.
    #
    # Return true when the key changes, with the entry's position, value subtree, and all associated comments preserved.
    # Return false when the existing key already equals **new_key**.
    #
    # Failed ops leave the doc unchanged. Callers must serialize mutations and emission against the same doc.
    #
    # Raise `InvalidPathError` for an empty path or `MissingPathError` for a missing source or intermediate key.
    # Raise `ExpectedMappingError` for a non-mapping root or intermediate value.
    # Raise `UnsupportedDocError` for a non-editable document even when the edit would otherwise return `false`.
    # Raise `RenameConflictError` when another collection entry already contains the **new_key** string and renaming would create a duplicate key.
    #
    # ```
    # doc = KYAML.parse_doc("{metadata: {name: web}}")
    # doc.rename({"metadata", "name"}, "title")  # => true
    # doc.rename({"metadata", "title"}, "title") # => false
    # doc.root["metadata"]["title"].as_s         # => "web"
    # ```
    def rename(path : Indexable(String), new_key : String) : Bool
      op = MutationOperation::Rename
      keys, parent = mutation_target(op, path)
      key = keys.last
      entry = parent[key]? || raise MissingPathError.new(op, keys, keys.size - 1, key)

      return false if key == new_key
      raise RenameConflictError.new(keys, new_key) if parent[new_key]?

      # Verify the dest key can actually be emitted before committing the rename op.
      Scalar.key(IO::Memory.new, new_key)
      entry.key = new_key
      true
    end
  end
end

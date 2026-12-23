require "./doc"
require "./doc_mutation_value"

module KYAML
  class Doc
    # Append **value** to the existing collection at **path**. Providing an empty path param targets the root node.
    #
    # A string entry in **path** targets a literal mapping key. An `Int32` entry in **path** targets a sequence element by its current zero-based index.
    #
    # A destination sequence can only receive one new element per append op.
    # A destination mapping can receive multiple new entries per append op, appended in payload order. Existing keys can't be overwritten.
    # Existing entries and elements retain their comments and relative order. Collection tail comments remain after the appended data.
    #
    # Return `true` when data is successfully appended.
    # Return `false` only when an empty mapping is attempted to be appended to a mapping. Any other case is a failure.
    #
    # Raise `MissingPathError` for a missing key or `InvalidSequenceIndexError` for an invalid index.
    # Raise `ExpectedMappingError` or `ExpectedSequenceError` for an incompatible path segment.
    # Raise `ExpectedContainerError` for a scalar target destination. Append only supports container targets.
    # Raise `UnsupportedDocError` if the doc is uneditable and can't support managed mutations.
    # Raise `InvalidMutationValueError` for an invalid payload.
    # Raise `AppendConflictError` when a normalized key already exists in the target destination mapping and would create a dupe.
    #
    # Failed ops are no-ops on the underlying doc. Callers must serialize edits and emission.
    #
    # ```
    # doc = KYAML.parse_doc("{spec: {ports: [80]}}")
    # doc.append({"spec", "ports"}, 443)      # => true
    # doc.append({"spec"}, {"replicas" => 3}) # => true
    # ```
    def append(path : Indexable(String | Int32), value) : Bool
      segments = Array(String | Int32).new(path.size) { |idx| path[idx] }
      target = append_destination(segments)
      prepared = MutationValue.new(MutationOperation::Append, segments).build(value)
      node = Owned::Tree.from_any(prepared).root

      if target.is_a?(Owned::Sequence)
        target.elements = target.elements + [Owned::Element.new(node)]
        return true
      end

      # If the target isn't a sequence (already handled above) then it's a mapping, which requires the value to be a mapping too.
      unless node.is_a?(Owned::Mapping)
        raise InvalidMutationValueError.new(MutationOperation::Append, segments, [] of String | Int32, "Expected a mapping payload")
      end

      return false if node.entries.empty?

      mapping = target.as(Owned::Mapping)

      node.entries.each do |entry|
        raise AppendConflictError.new(segments, entry.key) if mapping[entry.key]?
      end

      mapping.entries = mapping.entries + node.entries
      true
    end

    # Resolve the complete copied **path** before inspecting the payload.
    private def append_destination(path : Array(String | Int32)) : Owned::Mapping | Owned::Sequence
      op = MutationOperation::Append
      node = @tree.root

      unless path.empty?
        parent = mutation_parent(op, path)
        key = path.last

        if key.is_a?(Int32)
          node = parent.as(Owned::Sequence).elements[key].value
        else
          entry = parent.as(Owned::Mapping)[key]? || raise MissingPathError.new(op, path, path.size - 1, key)
          node = entry.value
        end
      end

      if node.is_a?(Owned::Scalar)
        location = path.empty? ? nil : path.size - 1
        raise ExpectedContainerError.new(path, location, "scalar (#{node.raw.class})")
      end

      require_editable(op, path) if path.empty?
      node.as(Owned::Mapping | Owned::Sequence)
    end
  end
end

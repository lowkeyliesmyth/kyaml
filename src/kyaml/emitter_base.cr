require "./scalar"

module KYAML
  # Share common output state and collection layout across all emission paths. `T` is the subclass's existing element type.
  # Subclasses supply sequence hooks, each_mapping_entry, and recursively emit their own values. Only the OwnedEmitter subclass provides and formats comments.
  # :nodoc:
  abstract class EmitterBase(T)
    # Start a new emitter on the caller's **io** at zero indent depth.
    def initialize(@io : IO)
      @indent = 0
    end

    # Each indent level is two spaces. Like sane people do.
    private def write_indent : Nil
      @indent.times { @io << "  " }
    end

    # Restore the enclosing indent depth level even if a child or stream write raises.
    private def with_indent(&) : Nil
      previous = @indent
      begin
        @indent += 1
        yield
      ensure
        @indent = previous
      end
    end

    # Write mapping **entries** in their existing order followed by any **tail** comments.
    private def emit_mapping(entries, tail = nil) : Nil
      has_tail = tail.try { |comments| !comments.empty? }

      if entries.empty? && !has_tail
        @io << "{}"
        return
      end

      @io << "{\n"
      with_indent do
        each_mapping_entry(entries) do |key, value, leading, trailing|
          leading.try { |comments| emit_comments(comments) }
          write_indent
          Scalar.key(@io, key, @indent)
          @io << ": "
          emit(value)
          @io << ','
          trailing.try { |comments| emit_trailing(comments) }
          @io << '\n'
        end

        tail.try { |comments| emit_comments(comments) }
      end
      write_indent
      @io << '}'
    end

    private abstract def cuddleable_element?(element : T) : Bool
    private abstract def emit_element(element : T) : Nil

    # A bare **element** doesn't have leading or trailing comments.
    private def emit_element_leading(element : T) : Nil
    end

    private def emit_element_trailing(element : T) : Nil
    end

    # Write **elements** in place as a KYAML sequence. Only the doc emitter supplies **tail** comments.
    private def emit_sequence(elements : Array(T), tail = nil) : Nil
      has_tail = tail.try { |comments| !comments.empty? }

      if elements.empty? && !has_tail
        @io << "[]"
        return
      end

      @io << '['

      if !has_tail && elements.all? { |elem| cuddleable_element?(elem) }
        elements.each_with_index do |elem, idx|
          @io << ", " if idx > 0
          emit_element(elem)
        end
      else
        @io << '\n'
        with_indent do
          elements.each do |elem|
            emit_element_leading(elem)
            write_indent
            emit_element(elem)
            @io << ','
            emit_element_trailing(elem)
            @io << '\n'
          end

          tail.try { |comments| emit_comments(comments) }
        end
        write_indent
      end

      @io << ']'
    end
  end
end

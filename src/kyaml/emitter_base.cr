module KYAML
  # Share common output state and sequence layout across all emission paths. `T` is the host classes' existing element type.
  # Subclasses test immediate elements and recursively emit their values. Only the doc emitter overrides the element comment hooks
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
        @indent += 1
        elements.each do |elem|
          emit_element_leading(elem)
          write_indent
          emit_element(elem)
          @io << ','
          emit_element_trailing(elem)
          @io << '\n'
        end

        tail.try { |comments| emit_comments(comments) }
        @indent -= 1
        write_indent
      end

      @io << ']'
    end
  end
end

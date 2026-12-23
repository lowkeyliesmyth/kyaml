require "./owned"
require "./emitter_base"
require "./scalar"
require "./error"

module KYAML
  # Render owned tree nodes and their comments as KYAML.
  # :nodoc:
  class OwnedEmitter < EmitterBase(Owned::Element)
    # Write **node** without a doc separator.
    #
    # Raise if **node** is not a scalar, mapping, or sequence.
    def emit(node : Owned::Node) : Nil
      case node
      when Owned::Scalar
        Scalar.write(@io, node.raw, @indent)
      when Owned::Mapping
        emit_mapping(node)
      when Owned::Sequence
        emit_sequence(node.elements, node.tail)
      else
        raise ArgumentError.new("Unsupported owned node type: #{node.class}")
      end
    end

    # Write the doc. Specifically the **tree**'s header comments, then the `---` doc delineator, the root, and a newline.
    def emit_doc(tree : Owned::Tree) : Nil
      tree.header.each do |comment|
        @io << '#' << comment.text << '\n'
      end
      @io << "---\n"
      emit(tree.root)
      @io << '\n'
    end

    # Write **mapping** in entry order with its comments.
    private def emit_mapping(mapping : Owned::Mapping) : Nil
      if mapping.entries.empty? && mapping.tail.empty?
        @io << "{}"
        return
      end

      @io << "{\n"
      @indent += 1
      mapping.entries.each do |entry|
        emit_comments(entry.leading)
        write_indent
        Scalar.key(@io, entry.key, @indent)
        @io << ": "
        emit(entry.value)
        @io << ','
        emit_trailing(entry.trailing)
        @io << '\n'
      end
      emit_comments(mapping.tail)
      @indent -= 1
      write_indent
      @io << '}'
    end

    # Assess if the immediate **element** value can be cuddled. Only direct element comments affect this sequence's layout.
    private def cuddleable_element?(element : Owned::Element) : Bool
      element.leading.empty? && element.trailing.empty? &&
        (element.value.is_a?(Owned::Mapping) || element.value.is_a?(Owned::Sequence))
    end

    # Recursively emit **element** at the current indent depth.
    private def emit_element(element : Owned::Element) : Nil
      emit(element.value)
    end

    # Write an **element**'s leading comments.
    private def emit_element_leading(element : Owned::Element) : Nil
      emit_comments(element.leading)
    end

    # Write an **element**'s trailing comments.
    private def emit_element_trailing(element : Owned::Element) : Nil
      emit_trailing(element.trailing)
    end

    # Write **comments** on separate lines at the current indentation.
    private def emit_comments(comments : Array(KYAML::Comment)) : Nil
      comments.each do |comment|
        write_indent
        @io << '#' << comment.text << '\n'
      end
    end

    # Write the first of **comments** on the current line and indent each remaining comment on its own line.
    private def emit_trailing(comments : Array(KYAML::Comment)) : Nil
      comments.each_with_index do |comment, index|
        if index.zero?
          @io << " #" << comment.text
        else
          @io << '\n'
          write_indent
          @io << '#' << comment.text
        end
      end
    end
  end
end

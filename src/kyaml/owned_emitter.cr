require "./owned"
require "./scalar"
require "./error"

module KYAML
  # Render owned nodes and their comments as KYAML.
  # :nodoc:
  class OwnedEmitter
    @indent : Int32

    # Create an emitter that writes KYAML to **io**.
    def initialize(@io : IO)
      @indent = 0
    end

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
        emit_sequence(node)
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

    # Write a cuddled **sequence** when eligible, otherwise start each element on a new indented line.
    #
    # An empty sequence is `[]`, but raises if it has tail comments.
    private def emit_sequence(sequence : Owned::Sequence) : Nil
      if sequence.elements.empty?
        unless sequence.tail.empty?
          raise KYAML::EmitError.new("Can't render sequence tail comments in an empty sequence.")
        end
        @io << "[]"
        return
      end

      if cuddleable?(sequence)
        @io << '['
        sequence.elements.each_with_index do |elem, index|
          @io << ", " if index > 0
          emit(elem.value)
        end
        @io << ']'
      else
        @io << "[\n"
        @indent += 1
        sequence.elements.each do |elem|
          emit_comments(elem.leading)
          write_indent
          emit(elem.value)
          @io << ','
          emit_trailing(elem.trailing)
          @io << '\n'
        end
        emit_comments(sequence.tail)
        @indent -= 1
        write_indent
        @io << ']'
      end
    end

    # Cuddle a nonempty **sequence** when every item in the sequence is a mapping or another sequence.
    #
    # A leading or trailing comment on any immediate element, or a tail comment on the sequence, prevents cuddling.
    # Comments inside child collections only affect their own layout.
    private def cuddleable?(sequence : Owned::Sequence) : Bool
      return false unless sequence.tail.empty?

      sequence.elements.all? do |elem|
        elem.leading.empty? && elem.trailing.empty? &&
          (elem.value.is_a?(Owned::Mapping) || elem.value.is_a?(Owned::Sequence))
      end
    end

    # Emit the accumulated count of indents to IO.
    private def write_indent : Nil
      @indent.times { @io << "  " }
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

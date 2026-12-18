module KYAML
  module Importer
    # Categorize the kind of gap a comment has inside a block collection.
    private enum BlockSlot
      EntryLeading
      MappingTail
      ElementLeading
      SequenceTail
    end

    # Describe where a comment attaches in a block collection.
    #
    # - **slot**: kind of gap
    # - **node**: owning key, element, or collection
    # - **indent**: expected indentation at the attachment point
    private record BlockHit,
      slot : BlockSlot,
      node : YAML::Nodes::Node,
      indent : Int32

    # Return the last line of a **node**'s content.
    #
    # Pin down a block collection's actual last line, since its reported end can extend to the next sibling or end of input.
    private def content_end_line(node : YAML::Nodes::Node) : Int32
      case node
      when YAML::Nodes::Mapping, YAML::Nodes::Sequence
        if node.style.block? && (last = node.nodes.last?)
          return content_end_line(last)
        end
      when YAML::Nodes::Scalar
        if (node.style.literal? || node.style.folded?) &&
           node.end_column == 1 && node.end_line > node.start_line
          return node.end_line - 1
        end
      end
      node.end_line
    end

    # Check source **lines** for if the **comment** only has whitespace in front of it on its line.
    private def standalone?(comment : KYAML::Comment, lines : Array(String)) : Bool
      line = lines[comment.line - 1]?
      return false unless line
      line[0, comment.column - 1].strip.empty?
    end

    # Find the block sequence element introduced by a dash at **line** and **column** in the **node**, using **lines** as an intermediate lookup reference. **lines** is the original yaml source split on each line into an array of strings,
    #
    # A comment after the dash belongs to the element whose value begins on a later line.
    #
    # ```
    # items`
    #   - # item
    #     value
    # ```
    private def dash_hit(
      node : YAML::Nodes::Node,
      line : Int32,
      column : Int32,
      lines : Array(String),
    ) : BlockHit?
      return unless node.start_line <= line <= node.end_line

      case node
      when YAML::Nodes::Mapping, YAML::Nodes::Sequence
        if node.is_a?(YAML::Nodes::Sequence) && node.style.block? && collection_start(node, lines)[1] == column
          element = node.nodes.find { |child| child.start_line >= line }

          # An implicit null on the dsah line must not transfer its comment to the next sequence element.
          return unless element && element.start_line > line

          return BlockHit.new(BlockSlot::ElementLeading, element, column)
        end

        node.nodes.each do |child|
          hit = dash_hit(child, line, column, lines)
          return hit if hit
        end
      end

      nil
    end

    # Search a block **sequence** for the location that a **comment** is attached. Use the original source **lines** to determine the block's indentation.
    private def sequence_block_hit(
      comment : KYAML::Comment,
      sequence : YAML::Nodes::Sequence,
      lines : Array(String),
    ) : BlockHit?
      return if sequence.nodes.empty?

      indent = collection_start(sequence, lines)[1]
      previous : YAML::Nodes::Node? = nil
      following : YAML::Nodes::Node? = nil

      sequence.nodes.each do |elem|
        if comment.line < elem.start_line
          following = elem
          break
        end
        previous = elem
      end

      nested = previous.try { |v| nested_block_hit(comment, v, lines) }
      return nested if nested && nested.indent > indent
      return nested if comment.column < indent

      if value = previous
        return nested if comment.line <= content_end_line(value)
      end

      if element = following
        BlockHit.new(BlockSlot::ElementLeading, element, indent)
      else
        nested || BlockHit.new(BlockSlot::SequenceTail, sequence, indent)
      end
    end

    # Search a block **mapping** for the location that a **comment** is attached. Use the original source **lines** to determine the block's indentation.
    private def mapping_block_hit(
      comment : KYAML::Comment,
      mapping : YAML::Nodes::Mapping,
      lines : Array(String),
    ) : BlockHit?
      first = mapping.nodes.first?
      return unless first
      indent = first.start_column
      previous : YAML::Nodes::Node? = nil
      following : YAML::Nodes::Node? = nil

      mapping.each do |k, v|
        if comment.line < k.start_line
          following = k
          break
        end
        previous = v
      end

      nested = previous.try { |v| nested_block_hit(comment, v, lines) }
      if nested && nested.indent > indent
        return nested
      end

      return nested if comment.column < indent
      if value = previous
        # Keep the nested element-leading hit if the nested sequence has a next element
        return nested if nested && nested.slot.element_leading?

        return nested if comment.line <= content_end_line(value)
      end

      if key = following
        BlockHit.new(BlockSlot::EntryLeading, key, indent)
      else
        nested || BlockHit.new(BlockSlot::MappingTail, mapping, indent)
      end
    end

    # Search a nested block collection **node** for the location that a **comment** is attached. Use the original source **lines** to determine the block's indentation.
    #
    # Return `nil` if the comment isn't found attached to the node or if the node isn't actually a block collection.
    private def nested_block_hit(
      comment : KYAML::Comment,
      node : YAML::Nodes::Node,
      lines : Array(String),
    ) : BlockHit?
      return if comment.line < node.start_line

      case node
      when YAML::Nodes::Mapping
        mapping_block_hit(comment, node, lines) if node.style.block?
      when YAML::Nodes::Sequence
        sequence_block_hit(comment, node, lines) if node.style.block?
      end
    end

    # Find where in a **doc**'s block **root** or its descendants node a standalone **comment** is attached.
    #
    # Ignores comments beyond the doc's end or on its explicit end marker calculated from the original source **lines**.
    private def block_hit(comment : KYAML::Comment, root : YAML::Nodes::Node, doc : YAML::Nodes::Document, lines : Array(String)) : BlockHit? # ameba:disable Metrics/CyclomaticComplexity
      # Comments after an explicit document end do not belong to the root collection.
      ending = lines[doc.end_line - 1]? if doc.end_line > 0
      if ending && ending.matches?(/\A\.\.\.(?:[ \t]|\z)/)
        return if comment.line >= doc.end_line
      end
      return if doc.end_line > 0 & comment.line > doc.end_line

      line = lines[comment.line - 1]
      return unless line

      prefix = line[0, comment.column - 1].rstrip

      unless prefix.empty?
        return unless prefix.strip == "-"
        return dash_hit(root, comment.line, prefix.size, lines)
      end

      case root
      when YAML::Nodes::Mapping
        mapping_block_hit(comment, root, lines) if root.style.block?
      when YAML::Nodes::Sequence
        sequence_block_hit(comment, root, lines) if root.style.block?
      end
    end
  end
end

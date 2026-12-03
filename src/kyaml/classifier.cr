require "yaml"
require "./any"
require "./comment"

# Example YAML with the legacy comment classifications:
# ```
# # header on doc
# ---
# # leading on outer
# outer:
#   foo: 1 # trailing on foo
#   bar: 2
#   # tail of the outer mapping
# # leading on baz
# baz: 3
# ```

module KYAML
  # Look up comments by node source identity during legacy emission time. Names the specific buckets of comment locations.
  #
  # Not a supported public interface.
  # :nodoc:
  struct ClassifiedComments
    # Return comments above both the doc `---` delimiter and root start lines.
    getter header : Array(KYAML::Comment)
    # Return leading comments grouped by the node they precede.
    getter leading : Hash(YAML::Nodes::Node, Array(KYAML::Comment))
    # Return at most a single trailing comment per node.
    getter trailing : Hash(YAML::Nodes::Node, KYAML::Comment)
    # Return a list of tail comments grouped by their owning node.
    getter tail : Hash(YAML::Nodes::Node, Array(KYAML::Comment))
    getter commented : Set(YAML::Nodes::Node)

    def initialize(
      @header : Array(KYAML::Comment) = [] of KYAML::Comment,
      @leading : Hash(YAML::Nodes::Node, Array(KYAML::Comment)) = {} of YAML::Nodes::Node => Array(KYAML::Comment),
      @trailing : Hash(YAML::Nodes::Node, KYAML::Comment) = {} of YAML::Nodes::Node => KYAML::Comment,
      @tail : Hash(YAML::Nodes::Node, Array(KYAML::Comment)) = {} of YAML::Nodes::Node => Array(KYAML::Comment),
      @commented : Set(YAML::Nodes::Node) = Set(YAML::Nodes::Node).new,
    )
    end
  end

  # :nodoc:
  module Classifier
    extend self

    # Classify **comments** against the retained **doc** source node tree for legacy emission.
    #
    # Return an empty result if the doc, root, or comments are empty or absent.
    def classify(doc : YAML::Nodes::Document?, comments : Array(KYAML::Comment)) : ClassifiedComments
      result = ClassifiedComments.new
      return result if doc.nil? || comments.empty?
      root = doc.nodes.first?
      return result if root.nil?

      comments.each do |cmt|
        if cmt.line < root.start_line && cmt.line < doc.start_line
          result.header << cmt
        else
          classify_into(cmt, root, child_indent_of(root), result)
        end
      end

      mark_commented(root, result)
      result
    end

    # Classify the **cmt** within the **container** node and record the comment classification **result**.
    #
    # Recursively walk into child collections if its line range and indentation admit the comment. Otherwise prefer a same-line trailing comment, then a leading comment on the next child, then a tail comment on the current node.
    #
    # TODO: Remove the unused `_child_indent` parameter.
    private def classify_into(cmt : KYAML::Comment, container : YAML::Nodes::Node, _child_indent : Int32, result : ClassifiedComments) : Nil # ameba:disable Metrics/CyclomaticComplexity
      units = child_units(container)

      units.each do |k, v|
        next unless v.is_a?(YAML::Nodes::Mapping) || v.is_a?(YAML::Nodes::Sequence)
        # A nested block collection can start on its first child's line, leaving the gap after a mapping key outside its source range.
        # For mapping entries, start on the line after the key ends to include that gap. Sequences (where k == v) keep the element's own start_line.
        lower = k.same?(v) ? v.start_line : k.end_line + 1
        if cmt.line >= lower && cmt.line <= v.end_line
          inner_indent = child_indent_of(v)
          if cmt.column >= inner_indent
            classify_into(cmt, v, inner_indent, result)
            return
          end
        end
      end

      units.each do |k, v|
        # primary case: trailing comment on the value node
        if cmt.line == v.end_line && cmt.column > v.end_column
          result.trailing[v] = cmt
          return
        end
        # edge case: trailing on the key node when value is on a later line
        # eg `foo: # x\n inner: 1`
        if k.same?(v) == false &&
           cmt.line == k.end_line && cmt.column > k.end_column &&
           v.start_line > k.end_line
          result.trailing[k] = cmt
          return
        end
      end

      units.each do |k, _|
        if cmt.line < k.start_line
          (result.leading[k] ||= [] of KYAML::Comment) << cmt
          return
        end
      end

      (result.tail[container] ||= [] of KYAML::Comment) << cmt
    end

    # Return each of the child pairs of a **container** node as a `{key_node, value_node}` tuple, or an empty array for a non-collection.
    #
    # Pair each mapping key with its value and each sequence item with itself.
    private def child_units(container : YAML::Nodes::Node) : Array(Tuple(YAML::Nodes::Node, YAML::Nodes::Node))
      case container
      when YAML::Nodes::Mapping
        result = [] of Tuple(YAML::Nodes::Node, YAML::Nodes::Node)
        container.nodes.each_slice(2) do |slice|
          k, v = slice
          result << {k, v}
        end
        result
      when YAML::Nodes::Sequence
        container.nodes.map { |node| {node, node} }
      else
        [] of Tuple(YAML::Nodes::Node, YAML::Nodes::Node)
      end
    end

    # Return the first **container** child's start column, or `1` if it has no children.
    private def child_indent_of(container : YAML::Nodes::Node) : Int32
      case container
      when YAML::Nodes::Mapping, YAML::Nodes::Sequence
        first = container.nodes.first?
        first ? first.start_column : 1
      else
        1
      end
    end

    # Return whether **node** was marked as commented. Legacy emission uses the marks to keep commented sequences from cuddling.
    #
    # Add each node in **node**'s subtree that has a comment on itself or one of its own descendants to the **result**'s `commented` set.
    private def mark_commented(node : YAML::Nodes::Node, result : ClassifiedComments) : Bool
      has = result.leading.has_key?(node) ||
            result.trailing.has_key?(node) ||
            result.tail.has_key?(node)

      case node
      when YAML::Nodes::Mapping, YAML::Nodes::Sequence
        node.nodes.each do |child|
          has = true if mark_commented(child, result)
        end
      end

      result.commented << node if has
      has
    end
  end
end

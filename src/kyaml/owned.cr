require "./any"
require "./comment"

module KYAML
  # Represent YAML values and their comment ownership as a tree.
  # :nodoc:
  module Owned
    alias Leaf = Bool | Int64 | Float64 | String?

    # Represent a value in the owned tree.
    abstract class Node
      # Return an isolated copy of this node and its descendants.
      abstract def clone : Node

      # Return this value as a detached `KYAML::Any` snapshot.
      abstract def to_any : KYAML::Any

      # Append this subtree's comments to **into** in emission order.
      abstract def append_comments(into : Array(KYAML::Comment)) : Nil
    end

    # Store a scalar YAML value.
    class Scalar < Node
      getter raw : Leaf

      # Store **raw** as this scalar's value.
      def initialize(@raw : Leaf)
      end

      # Copy this scalar without changing its value.
      def clone : Node
        Scalar.new(@raw)
      end

      # Wrap this scalar's value as a `KYAML::Any`.
      def to_any : KYAML::Any
        KYAML::Any.new(@raw)
      end

      # Scalar comments always belong to the containing entry or element. Leave **into** unchanged because scalar nodes can't own comments.
      def append_comments(into : Array(KYAML::Comment)) : Nil
      end
    end

    # Give a mapping key and value a shared identity for comment ownership.
    class Entry
      property key : String
      property value : Node
      getter leading : Array(KYAML::Comment)
      getter trailing : Array(KYAML::Comment)

      # Store **key** with the owned node **value** and its **leading** and **trailing** comment arrays.
      def initialize(
        @key : String,
        @value : Node,
        *,
        @leading = [] of KYAML::Comment,
        @trailing = [] of KYAML::Comment,
      )
      end

      # Deep-copy this entry's value tree and comments while preserving its key.
      def clone : Entry
        Entry.new(@key, @value.clone, leading: @leading.dup, trailing: @trailing.dup)
      end

      # Append this entry's comments in emission order to **into**.
      def append_comments(into : Array(KYAML::Comment)) : Nil
        into.concat(@leading)
        @value.append_comments(into)
        into.concat(@trailing)
      end
    end

    # Give a sequence value its own identity so it can own comments.
    class Element
      property value : Node
      getter leading : Array(KYAML::Comment)
      getter trailing : Array(KYAML::Comment)

      # Store the owned node **value** and its **leading** and **trailing** comment arrays.
      def initialize(
        @value : Node,
        *,
        @leading = [] of KYAML::Comment,
        @trailing = [] of KYAML::Comment,
      )
      end

      # Deep-copy this element's value tree and comment arrays.
      def clone : Element
        Element.new(@value.clone, leading: @leading.dup, trailing: @trailing.dup)
      end

      # Return this element's value as a detached `KYAML::Any` snapshot.
      def to_any : KYAML::Any
        @value.to_any
      end

      # Append this element's comments in emission order to **into**.
      def append_comments(into : Array(KYAML::Comment)) : Nil
        into.concat(@leading)
        @value.append_comments(into)
        into.concat(@trailing)
      end
    end

    # Store mapping entries in order without merging their identities.
    class Mapping < Node
      property entries : Array(Entry)
      getter tail : Array(KYAML::Comment)

      # Store the ordered **entries** and the **tail** comments.
      def initialize(
        @entries = [] of Entry,
        *,
        @tail = [] of KYAML::Comment,
      )
      end

      # Return the first entry matching **key**, or nil.
      def []?(key : String) : Entry?
        @entries.find { |entry| entry.key == key }
      end

      # Copy this mapping's entries, value trees, and comment arrays.
      def clone : Node
        Mapping.new(@entries.map(&.clone), tail: @tail.dup)
      end

      # Return a detached `KYAML::Any` mapping in entry order. Last value wins for duplicate keys.
      def to_any : KYAML::Any
        raw = {} of String => KYAML::Any
        @entries.each do |entry|
          raw[entry.key] = entry.value.to_any
        end
        KYAML::Any.new(raw)
      end

      # Append each entry's comments in emission order to **into**.
      def append_comments(into : Array(KYAML::Comment)) : Nil
        @entries.each(&.append_comments(into))
        into.concat(@tail)
      end
    end

    # Store ordered values as elements with distinct identities.
    class Sequence < Node
      property elements : Array(Element)
      getter tail : Array(KYAML::Comment)

      # Store the ordered **elements** and the **tail** comment array.
      def initialize(
        @elements = [] of Element,
        *,
        @tail = [] of KYAML::Comment,
      )
      end

      # Copy this sequence's elements, value trees, and tail comment.
      def clone : Node
        Sequence.new(@elements.map(&.clone), tail: @tail.dup)
      end

      # Return a detached `KYAML::Any` sequence in element order.
      def to_any : KYAML::Any
        KYAML::Any.new(@elements.map(&.to_any))
      end

      # Append the sequence's comments in emission order to **into**.
      def append_comments(into : Array(KYAML::Comment)) : Nil
        @elements.each(&.append_comments(into))
        into.concat(tail)
      end
    end

    # Own a doc's root node and header comments.
    class Tree
      getter root : Node
      getter header : Array(KYAML::Comment)

      # Store the owned node **root** and the **header** comment array.
      def initialize(
        @root : Node,
        *,
        @header = [] of KYAML::Comment,
      )
      end

      # Build a comment-free tree from an acyclic **value**.
      def self.from_any(value : KYAML::Any) : Tree
        Tree.new(build(value.raw))
      end

      # Convert **raw** and its descendants into owned nodes.
      private def self.build(raw : KYAML::Any::Type) : Node
        case raw
        when Array(KYAML::Any)
          elements = raw.map do |value|
            Element.new(build(value.raw))
          end
          Sequence.new(elements)
        when Hash(String, KYAML::Any)
          entries = raw.map do |key, value|
            Entry.new(key, build(value.raw))
          end
          Mapping.new(entries)
        else
          Scalar.new(raw.as(Leaf))
        end
      end

      # Return a detached `KYAML::Any` snapshot of the root value.
      def to_any : KYAML::Any
        @root.to_any
      end

      # Deep-copy the target root subtree and header.
      def clone : Tree
        Tree.new(@root.clone, header: @header.dup)
      end

      # Return a new comments array in emission order.
      def comments : Array(KYAML::Comment)
        result = @header.dup
        @root.append_comments(result)
        result
      end
    end
  end
end

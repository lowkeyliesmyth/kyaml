require "./any"
require "./comment"
require "./doc"
require "./owned_emitter"
require "./error"
require "./classifier"
require "./scalar"
require "yaml"

module KYAML
  # Render bare KYAML text values without full document header framing.
  class Emitter
    # Create an emitter that writes canonical KYAML to **io**.
    def initialize(@io : IO)
      @comments = ClassifiedComments.new
      @legacy = false
      @indent = 0
    end

    # Create an emitter that preserves legacy doc formatting using **comments** and writes to **io**.
    # :nodoc:
    protected def initialize(@io : IO, @comments : ClassifiedComments)
      @legacy = true
      @indent = 0
    end

    # Write **value** as bare KYAML compliant text without a document header.
    def emit(value : KYAML::Any::Type) : Nil
      emit(value, nil)
    end

    # Use **source** node for internal legacy comment lookup when rendering **value** as bare KYAML compliant text without a document header.
    # :nodoc:
    protected def emit(value : KYAML::Any::Type, source : YAML::Nodes::Node?) : Nil
      case value
      in Nil                      then Scalar.write(@io, value, @indent)
      in Bool                     then Scalar.write(@io, value, @indent)
      in Int64                    then Scalar.write(@io, value, @indent)
      in Float64                  then Scalar.write(@io, value, @indent)
      in String                   then Scalar.write(@io, value, @indent)
      in Array(KYAML::Any)        then emit_sequence(value, source)
      in Hash(String, KYAML::Any) then emit_mapping(value, source)
      end
    end

    # Write **array** as a sequence, using **source** for legacy comment lookup.
    private def emit_sequence(array : Array(KYAML::Any), source : YAML::Nodes::Node? = nil) : Nil
      if array.empty?
        @io << "[]"
        return
      end

      if cuddleable?(array, source)
        emit_cuddled_sequence(array, source)
      else
        emit_uncuddled_sequence(array, source)
      end
    end

    # Write each element of **array** uncuddled on its own indented line, using **source** for element and tail comments.
    private def emit_uncuddled_sequence(array : Array(KYAML::Any), source : YAML::Nodes::Node? = nil) : Nil
      seq = source.as?(YAML::Nodes::Sequence)
      @io << "[\n"
      @indent += 1
      array.each_with_index do |elem, i|
        elem_source = seq.try &.nodes[i]?
        emit_leading(elem_source)
        write_indent
        emit(elem.raw, elem_source)
        @io << ','
        emit_trailing(elem_source)
        @io << "\n"
      end
      emit_tail(source)
      @indent -= 1
      write_indent
      @io << ']'
    end

    # Cuddle up adjacent elements of **array** with a `, ` on the same line.
    #
    # Optional **source** nodes are passed along for legacy comment lookup to skip cuddling during emission if a subtree has a comment.
    private def emit_cuddled_sequence(array : Array(KYAML::Any), source : YAML::Nodes::Node? = nil) : Nil
      seq = source.as?(YAML::Nodes::Sequence)
      @io << '['
      array.each_with_index do |elem, i|
        @io << ", " if i > 0
        emit(elem.raw, seq.try &.nodes[i]?)
      end
      @io << ']'
    end

    # Cuddle a nonempty **array** when every item in the sequence is a mapping or another sequence. Mixed collection kinds and empty child collections are eligible for cuddling.
    #
    # Legacy docs use **source** to  check the original comment placement for cuddle-ability.
    private def cuddleable?(array : Array(KYAML::Any), source : YAML::Nodes::Node? = nil) : Bool
      return legacy_cuddleable?(array, source) if @legacy

      array.all? do |elem|
        raw = elem.raw
        raw.is_a?(Hash) || raw.is_a?(Array)
      end
    end

    # Preserve the original 0.3.2 cuddling rules for uneditable docs.
    #
    # Require nonempty collections of the same kind. A comment anywhere in the source subtree prevents cuddling.
    private def legacy_cuddleable?(array : Array(KYAML::Any), source : YAML::Nodes::Node? = nil) : Bool
      # A sequence whose source subtree has any comment cannot be collapsed
      return false if source && @comments.commented.includes?(source)

      first = array.first.raw
      case first
      when Hash(String, KYAML::Any)
        return false if first.empty?

        array.all? do |elem|
          raw = elem.raw
          raw.is_a?(Hash(String, KYAML::Any)) && !raw.empty?
        end
      when Array(KYAML::Any)
        return false if first.empty?

        array.all? do |elem|
          raw = elem.raw
          raw.is_a?(Array(KYAML::Any)) && !raw.empty?
        end
      else
        false
      end
    end

    # Write any leading comments above the **source** node, each on its own indented line.
    private def emit_leading(source : YAML::Nodes::Node?) : Nil
      return if source.nil?
      @comments.leading[source]?.try &.each do |cmt|
        write_indent
        @io << '#' << cmt.text << "\n"
      end
    end

    # Append any trailing comment to the **source** node without ending the line.
    private def emit_trailing(source : YAML::Nodes::Node?) : Nil
      return if source.nil?
      cmt = @comments.trailing[source]?
      return if cmt.nil?
      @io << " #" << cmt.text
    end

    # Write any tail comments on the **source** node as indented lines before the closing delimiter.
    private def emit_tail(source : YAML::Nodes::Node?) : Nil
      return if source.nil?
      @comments.tail[source]?.try &.each do |cmt|
        write_indent
        @io << '#' << cmt.text << "\n"
      end
    end

    # Write the current indentation level to `Emitter.io` as two-space indents.
    private def write_indent : Nil
      @indent.times { @io << "  " }
    end

    # Write **hash** as an indented mapping, optionally using **source** for legacy comment lookup and preservation.
    private def emit_mapping(hash : Hash(String, KYAML::Any), source : YAML::Nodes::Node? = nil) : Nil
      if hash.empty?
        @io << "{}"
        return
      end

      mapping = source.as?(YAML::Nodes::Mapping)

      @io << "{\n"
      @indent += 1
      hash.each_with_index do |(k, v), i|
        key_source = mapping.try &.nodes[i * 2]?
        val_source = mapping.try &.nodes[i * 2 + 1]?
        emit_leading(key_source)
        write_indent
        Scalar.key(@io, k, @indent)
        @io << ": "
        emit(v.raw, val_source)
        @io << ','
        emit_trailing(val_source)
        @io << '\n'
      end
      emit_tail(source)
      @indent -= 1
      write_indent
      @io << '}'
    end
  end

  # Module-level convenience methods for emitting KYAML values.

  # Emit bare KYAML **value** to **io**.
  def self.emit(value : KYAML::Any::Type, io : IO) : Nil
    Emitter.new(io).emit(value)
  end

  # Render **value** as bare KYAML.
  def self.emit(value : KYAML::Any::Type) : String
    String.build { |io| emit(value, io) }
  end

  # Write **doc** to **io** with a `---` header, supported comments, and a final closing newline.
  def self.emit_doc(doc : KYAML::Doc, io : IO) : Nil
    case state = doc.state
    when Owned::Tree
      OwnedEmitter.new(io).emit_doc(state)
    when Doc::LegacyState
      comments = Classifier.classify(state.yaml_doc, state.comments)
      comments.header.each do |comment|
        io << '#' << comment.text << '\n'
      end
      io << "---\n"
      root_source = state.yaml_doc.try &.nodes.first?
      Emitter.new(io, comments).emit(state.root.raw, root_source)
      io << '\n'
    else
      raise ArgumentError.new("Unsupported document state")
    end
  end

  # Write **doc** as a complete KYAML document.
  def self.emit_doc(doc : KYAML::Doc) : String
    String.build { |io| emit_doc(doc, io) }
  end

  # Write **docs** to **io** as complete KYAML docs in iteration order, each with a `---` header.
  def self.emit_all_docs(docs : Enumerable(KYAML::Doc), io : IO) : Nil
    docs.each { |doc| emit_doc(doc, io) }
  end

  # Write **docs** as a KYAML stream with a `---` header for each document.
  def self.emit_all_docs(docs : Enumerable(KYAML::Doc)) : String
    String.build { |io| emit_all_docs(docs, io) }
  end
end

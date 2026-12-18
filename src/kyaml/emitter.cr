require "./any"
require "./comment"
require "./doc"
require "./owned_emitter"
require "./error"
require "./scalar"
require "yaml"

module KYAML
  # Render bare KYAML text values without full document header framing.
  class Emitter
    # Create an emitter that writes canonical KYAML to **io**.
    def initialize(@io : IO)
      @indent = 0
    end

    # Write **value** as bare KYAML compliant text without a document header.
    def emit(value : KYAML::Any::Type) : Nil
      case value
      in Nil                      then Scalar.write(@io, value, @indent)
      in Bool                     then Scalar.write(@io, value, @indent)
      in Int64                    then Scalar.write(@io, value, @indent)
      in Float64                  then Scalar.write(@io, value, @indent)
      in String                   then Scalar.write(@io, value, @indent)
      in Array(KYAML::Any)        then emit_sequence(value)
      in Hash(String, KYAML::Any) then emit_mapping(value)
      end
    end

    # Write **array** as a KYAML sequence.
    private def emit_sequence(array : Array(KYAML::Any)) : Nil
      if array.empty?
        @io << "[]"
        return
      end

      if cuddleable?(array)
        emit_cuddled_sequence(array)
      else
        emit_uncuddled_sequence(array)
      end
    end

    # Write each element of **array** uncuddled on its own indented line.
    private def emit_uncuddled_sequence(array : Array(KYAML::Any)) : Nil
      @io << "[\n"
      @indent += 1
      array.each do |elem|
        write_indent
        emit(elem.raw)
        @io << ','
        @io << "\n"
      end
      @indent -= 1
      write_indent
      @io << ']'
    end

    # Write each element of **array** on its own indented line.
    #
    private def emit_cuddled_sequence(array : Array(KYAML::Any)) : Nil
      @io << '['
      array.each_with_index do |elem, i|
        @io << ", " if i > 0
        emit(elem.raw)
      end
      @io << ']'
    end

    # Cuddle a nonempty **array** when every item in the sequence is a mapping or another sequence. Mixed collection kinds and empty child collections are eligible for cuddling.
    #
    private def cuddleable?(array : Array(KYAML::Any)) : Bool
      array.all? do |elem|
        raw = elem.raw
        raw.is_a?(Hash) || raw.is_a?(Array)
      end
    end

    # Write the current indentation level as two-space indents.
    private def write_indent : Nil
      @indent.times { @io << "  " }
    end

    # Write **hash** as an indented mapping.
    private def emit_mapping(hash : Hash(String, KYAML::Any)) : Nil
      if hash.empty?
        @io << "{}"
        return
      end

      @io << "{\n"
      @indent += 1
      hash.each do |k, v|
        write_indent
        Scalar.key(@io, k, @indent)
        @io << ": "
        emit(v.raw)
        @io << ','
        @io << '\n'
      end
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

  # Write **doc** to **io** as KYAML with a `---` header and a final closing newline.
  #
  # Only comments with established owners are emitted.
  # But omitted comments are still available through `Doc#comments`
  def self.emit_doc(doc : KYAML::Doc, io : IO) : Nil
    OwnedEmitter.new(io).emit_doc(doc.tree)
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

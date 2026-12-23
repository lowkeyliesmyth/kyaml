require "./any"
require "./emitter_base"
require "./comment"
require "./doc"
require "./owned_emitter"
require "./error"
require "./scalar"
require "yaml"

module KYAML
  # Render bare KYAML text values without full document header framing.
  class Emitter < EmitterBase(KYAML::Any)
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

    # Assess if the immediate **element** value can be cuddled.
    private def cuddleable_element?(element : KYAML::Any) : Bool
      raw = element.raw
      raw.is_a?(Hash) || raw.is_a?(Array)
    end

    # Recursively emit **element** at the current indent depth.
    private def emit_element(element : KYAML::Any) : Nil
      emit(element.raw)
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

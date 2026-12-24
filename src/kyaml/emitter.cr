require "./any"
require "./emitter_base"
require "./comment"
require "./doc"
require "./owned_emitter"
require "./error"
require "./scalar"
require "yaml"

module KYAML
  # Write bare KYAML values without doc framing or comments.
  class Emitter < EmitterBase(KYAML::Any)
    # Write **value** as bare KYAML without a doc header.
    #
    # Errors propagate to the caller and can leave partial output in the IO. Before emitter reuse, discard or truncate that output and ensure the stream is writable.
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

    # Check if the **element** value can be cuddled.
    private def cuddleable_element?(element : KYAML::Any) : Bool
      raw = element.raw
      raw.is_a?(Hash) || raw.is_a?(Array)
    end

    # Recursively emit **element** at the current indent depth.
    private def emit_element(element : KYAML::Any) : Nil
      emit(element.raw)
    end

    # Yield each key and raw value from **hash**, with `nil` for both leading and trailing comment groups.
    private def each_mapping_entry(hash : Hash(String, KYAML::Any), &) : Nil
      hash.each do |k, v|
        yield k, v.raw, nil, nil
      end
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

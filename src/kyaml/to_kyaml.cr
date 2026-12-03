require "./any"
require "./emitter"

module KYAML
  # Write **object** as bare KYAML without a doc header to **io**.
  #
  # Accepts supported scalars, `KYAML::Any`, arrays, and hashes. Use `KYAML::Serializable` for field-based serialization of classes and structs.
  def self.emit(object, io : IO) : Nil
    Emitter.new(io).emit(normalize(object))
  end

  # :ditto:
  def self.emit(object) : String
    String.build { |io| emit(object, io) }
  end

  # Write each element of **objects** to **io** as a separate KYAML doc with a `---` header.
  #
  # Write nothing if **objects** is empty.
  def self.emit_all(objects : Enumerable, io : IO) : Nil
    objects.each do |object|
      io << "---\n"
      emit(object, io)
      io << '\n'
    end
  end

  # :ditto:
  def self.emit_all(objects : Enumerable) : String
    String.build { |io| emit_all(objects, io) }
  end

  # Convert **value** for emission. Collection overloads recurse into array elements and hash values and stringify hash keys.
  def self.normalize(value : Nil) : KYAML::Any::Type
    nil
  end

  # :nodoc:
  def self.normalize(value : Bool) : KYAML::Any::Type
    value
  end

  # :nodoc:
  def self.normalize(value : Int) : KYAML::Any::Type
    value.to_i64
  end

  # :nodoc:
  def self.normalize(value : Float) : KYAML::Any::Type
    value.to_f64
  end

  # :nodoc:
  def self.normalize(value : String | Symbol | Char) : KYAML::Any::Type
    value.to_s
  end

  # :nodoc:
  def self.normalize(value : KYAML::Any) : KYAML::Any::Type
    value.raw
  end

  # :nodoc:
  def self.normalize(value : Array) : KYAML::Any::Type
    value.map { |elem| KYAML::Any.new(normalize(elem)) }
  end

  # :nodoc:
  def self.normalize(value : Hash) : KYAML::Any::Type
    normalized = {} of String => KYAML::Any
    value.each do |k, v|
      normalized[k.to_s] = KYAML::Any.new(normalize(v))
    end
    normalized
  end
end

class Object
  # Emits `self` as KYAML to *io*.
  def to_kyaml(io : IO) : Nil
    KYAML.emit(self, io)
  end

  # Emits `self` as KYAML and returns it as a `String`.
  def to_kyaml : String
    KYAML.emit(self)
  end
end

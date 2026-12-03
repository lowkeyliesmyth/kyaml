require "json"
require "yaml"
require "./error"

# KYAML::Any is a wrapper around all possible KYAML value types and is used for walking dynamic K/YAML structures safely. The interface is modeled after upstream `YAML::Any`.
#
# Lookup methods return values wrapped in an Any, and `#each` yields wrapped values paired up with their indices or keys. Use the `as_*` methods to unwrap a value to a coerced type. The `?` variants return `nil` on a type mismatch.
struct KYAML::Any
  # Represent all valid KYAML value types.
  # Notable deviations from core YAML::Any:
  # - KYAML treats timestamps as quoted strings, so Time is omitted
  # - KYAML has no binary or set types, so Bytes and Set are omitted
  # - KYAML requires all map keys to be strings (JSON compatibility constraint)
  alias Type = Array(KYAML::Any) | Bool | Float64 | Hash(String, KYAML::Any) | Int64 | String?

  # Return the underlying value without copying it.
  getter raw : Type

  # Deserialize **node** into a `KYAML::Any` with **ctx** as the shared parse context.
  #
  # Mapping keys are read as strings, timestamp and binary text are stored as scalars, and YAML alias and merge keys are resolved.
  #
  # Raise `KYAML::ParseError` for an alias without a resolved anchor or an otherwise unsupported node type.
  def self.new(ctx : YAML::ParseContext, node : YAML::Nodes::Node)
    case node
    when YAML::Nodes::Scalar
      value = YAML::Schema::Core.parse_scalar(node)
      case value
      when Time, Bytes
        new(node.value)
      else
        new(value)
      end
    when YAML::Nodes::Sequence
      new(Array(KYAML::Any).new(ctx, node))
    when YAML::Nodes::Mapping
      new(Hash(String, KYAML::Any).new(ctx, node))
    when YAML::Nodes::Alias
      if anchor_value = node.value
        new(ctx, anchor_value)
      else
        raise KYAML::ParseError.new("YAML alias node is missing its anchor value")
      end
    else
      raise KYAML::ParseError.new("Unexpected YAML node type: #{node.class}")
    end
  end

  # Wrap **raw** without converting it.
  def initialize(@raw : Type)
  end

  # Wrap **raw** as an `Int64`. Raise on overflow.
  def self.new(raw : Int)
    new(raw.to_i64)
  end

  # Wrap **raw** as a `Float64`.
  def self.new(raw : Float)
    new(raw.to_f64)
  end

  # Count sequence elements or mapping entries. Raises a TypeError on other values.
  def size : Int
    case object = @raw
    when Array
      object.size
    when Hash
      object.size
    else
      raise KYAML::TypeError.new("Array or Hash", "#{object.class}")
    end
  end

  # Look up a value by **index_or_key**, using an integer for sequences or a string for mappings.
  #
  # Raise on a missing key or out of bounds index, or a TypeError if the lookup type doesn't match the wrapped value type.
  def [](index_or_key : Int | String) : KYAML::Any
    case object = @raw
    when Array
      if index_or_key.is_a?(Int)
        object[index_or_key]
      else
        raise KYAML::TypeError.new("Array", object.class.to_s)
      end
    when Hash
      if index_or_key.is_a?(String)
        object[index_or_key]
      else
        raise KYAML::TypeError.new("Hash", object.class.to_s)
      end
    else
      raise KYAML::TypeError.new("Array or Hash", object.class.to_s)
    end
  end

  # Look up a value by **index_or_key**, using an integer for sequences or a string for mappings.
  #
  # Return `nil` for a missing key, an out of bounds index, or the wrong lookup type. Raise a TypeError if the wrapped value type isn't a collection.
  def []?(index_or_key : Int | String) : KYAML::Any?
    case object = @raw
    when Array
      if index_or_key.is_a?(Int)
        object[index_or_key]?
      end
    when Hash
      if index_or_key.is_a?(String)
        object[index_or_key]?
      end
    else
      raise KYAML::TypeError.new("Array or Hash", object.class.to_s)
    end
  end

  # Follow **index_or_key** and **subkeys** on the collection. Only accepts `Int` for a sequence` and `String` for a mapping.
  #
  # Return `nil` for a missing entry, a wrong lookup type, or a non-collection at the final lookup. Raise a `TypeError` on lookups against non-collection types.
  def dig?(index_or_key : Int | String, *subkeys) : KYAML::Any?
    self[index_or_key]?.try &.dig?(*subkeys)
  end

  # :nodoc:
  def dig?(index_or_key : Int | String) : KYAML::Any?
    case @raw
    when Array
      if index_or_key.is_a?(Int)
        self[index_or_key]?
      end
    when Hash
      if index_or_key.is_a?(String)
        self[index_or_key]?
      end
    end
  end

  # Follow **index_or_key** and **subkeys** on the collection.
  #
  # Raise if a lookup fails.
  def dig(index_or_key : Int | String, *subkeys) : KYAML::Any
    self[index_or_key].dig(*subkeys)
  end

  # :nodoc:
  def dig(index_or_key : Int | String) : KYAML::Any
    self[index_or_key]
  end

  # Yield each collection's index or key followed by the wrapped `KYAML::Any` value.
  #
  # The block's first arg is an `Int32 | String`. Raise a TypeError if the wrapped value is not a collection.
  def each(&) : Nil
    case object = @raw
    when Array
      object.each_with_index do |elem, index|
        yield index, elem
      end
    when Hash
      object.each do |k, v|
        yield k, v
      end
    else
      raise KYAML::TypeError.new("Array or Hash", "#{object.class}")
    end
  end

  # Assert that the wrapped value is `nil`, or raise for any other value.
  def as_nil : Nil
    @raw.as(Nil)
  end

  # Return the wrapped boolean, or raise on a type mismatch.
  def as_bool : Bool
    @raw.as(Bool)
  end

  # Return the wrapped boolean, or `nil` on a type mismatch.
  def as_bool? : Bool?
    as_bool if @raw.is_a?(Bool)
  end

  # Return the wrapped string, or raise on a type mismatch.
  def as_s : String
    @raw.as(String)
  end

  # Return the wrapped string, or `nil` on a type mismatch.
  def as_s? : String?
    @raw.as?(String)
  end

  # Return the wrapped int, or raise on a type mismatch.
  def as_i64 : Int64
    @raw.as(Int64)
  end

  # Return the wrapped int, or `nil` on a type mismatch.
  def as_i64? : Int64?
    @raw.as?(Int64)
  end

  # Convert the wrapped int, or raise on a type mismatch or overflow.
  def as_i : Int32
    @raw.as(Int64).to_i
  end

  # Convert the wrapped int, or return `nil` for a non-int. Raise on overflow.
  def as_i? : Int32?
    as_i if @raw.is_a?(Int64)
  end

  # Return the wrapped float or convert a wrapped int. Raise for non-numeric values.
  def as_f : Float64
    case raw = @raw
    when Int
      raw.to_f
    else
      raw.as(Float64)
    end
  end

  # Return the wrapped float or convert a wrapped int. Return `nil` for non-numeric values.
  def as_f? : Float64?
    case raw = @raw
    when Int
      raw.to_f
    else
      raw.as?(Float64)
    end
  end

  # Convert the wrapped float or int. Return `nil` for a non-numeric value.
  def as_f32? : Float32?
    case raw = @raw
    when Int
      raw.to_f32
    when Float64
      raw.to_f32
    end
  end

  # Return the wrapped sequence, or raise on a type mismatch.
  def as_a : Array(KYAML::Any)
    @raw.as(Array)
  end

  # Return the wrapped sequence, or `nil` on a type mismatch.
  def as_a? : Array(KYAML::Any)?
    @raw.as?(Array)
  end

  # Return the wrapped mapping, or raise on a type mismatch.
  def as_h : Hash(String, KYAML::Any)
    @raw.as(Hash)
  end

  # Return the wrapped mapping without copying it, or `nil` on a type mismatch.
  def as_h? : Hash(String, KYAML::Any)?
    @raw.as?(Hash)
  end

  # Write the inspect representation of the underlying unwrapped value to **io**.
  def inspect(io : IO) : Nil
    @raw.inspect(io)
  end

  # Write the string representation of the wrapped value to **io**.
  def to_s(io : IO) : Nil
    @raw.to_s(io)
  end

  # :nodoc:
  def pretty_print(pp)
    @raw.pretty_print(pp)
  end

  # Compare the wrapped value with **other**s unwrapped value.
  def ==(other : KYAML::Any) : Bool
    raw == other.raw
  end

  # Compare the wrapped value with **other**.
  def ==(other) : Bool
    raw == other
  end

  # See `Object#hash(hasher)`
  def_hash raw

  # Emit this value as KYAML to the given IO.
  def to_kyaml(io : IO) : Nil
    KYAML.emit(raw, io)
  end

  # Emit this value as KYAML and returns it as a string.
  def to_kyaml : String
    KYAML.emit(raw)
  end

  # Emits this value as JSON.
  def to_json(builder : JSON::Builder) : Nil
    raw.to_json(builder)
  end

  # Wrap a shallow copy of the underlying value.
  def dup
    KYAML::Any.new(raw.dup)
  end

  # Wrap a deep copy of the underlying value.
  def clone
    KYAML::Any.new(raw.clone)
  end

  # Convert the wrapped value to a JSON object key, or raise `JSON::Error` if it's unsupported.
  def to_json_object_key : String
    raw = @raw
    if raw.responds_to?(:to_json_object_key)
      raw.to_json_object_key
    else
      raise JSON::Error.new("Can't convert #{raw.class} to a JSON object key")
    end
  end
end

class Class
  # Check whether the value wrapped by **other** is an instance of this type.
  def ===(other : KYAML::Any)
    self === other.raw
  end
end

struct Value
  # Compare with the value wrapped by **other**.
  def ==(other : KYAML::Any)
    self == other.raw
  end
end

struct Struct
  # Compare with the value wrapped by **other**.
  def ==(other : KYAML::Any)
    self == other.raw
  end
end

class Reference
  # Compare with the value wrapped by **other**.
  def ==(other : KYAML::Any)
    self == other.raw
  end
end

class Array
  # Compare with the value wrapped by **other**.
  def ==(other : KYAML::Any)
    self == other.raw
  end
end

class Hash
  # Compare with the value wrapped by **other**.
  def ==(other : KYAML::Any)
    self == other.raw
  end
end

class Regex
  # Match against the value wrapped by **other** and propagate match data only on successful match.
  def ===(other : KYAML::Any)
    value = self === other.raw
    $~ = $~ if value
    value
  end
end

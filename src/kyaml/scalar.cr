require "yaml"
require "./error"

module KYAML
  # Write KYAML scalar values and mapping keys directly to an output stream.
  module Scalar
    extend self

    # Write the KYAML-supported type scalar **value** to **io**, using **indent** as the current indent level only for strings with newlines.
    #
    # Raise if **value** is a NaN or infinity Float.
    def write(io : IO, value : Nil, indent : Int32 = 0) : Nil
      io << "null"
    end

    # :ditto:
    def write(io : IO, value : Bool, indent : Int32 = 0) : Nil
      io << value
    end

    # :ditto:
    def write(io : IO, value : Int64, indent : Int32 = 0) : Nil
      io << value
    end

    # :ditto:
    def write(io : IO, value : Float64, indent : Int32 = 0) : Nil
      float(io, value)
    end

    # :ditto:
    def write(io : IO, value : String, indent : Int32 = 0) : Nil
      string(io, value, indent)
    end

    # Write out a finite float **value** to **io**.
    #
    # Raise if **value** is a NaN or infinity Float.
    def float(io : IO, value : Float64) : Nil
      unless value.finite?
        raise KYAML::EmitError.new("cannot emit non-finite float: #{value}")
      end
      io << value
    end

    # Write a string **value** to **io** with doublequotes, using **indent** as the current indent level only for strings with newlines.
    def string(io : IO, value : String, indent : Int32 = 0) : Nil
      if value.includes?('\n')
        folded_string(io, value, indent)
      else
        io << '"'
        value.each_char { |char| escaped_char(io, char) }
        io << '"'
      end
    end

    # Write mapping **key** to **io**. Doublequote **key** unless it is safe as a plain key. **indent** is the current indent level for folded lines in multiline keys.
    def key(io : IO, key : String, indent : Int32 = 0) : Nil
      if safe_unquoted_key?(key)
        io << key
      else
        string(io, key, indent)
      end
    end

    # Check whether **key** is a string that matches the YAML core schema plain-key character rules.
    def safe_unquoted_key?(key : String) : Bool
      return false unless key.matches?(/\A[A-Za-z_][A-Za-z0-9_\-.]*\z/)
      probe = YAML::Nodes::Scalar.new(key)
      probe.style = YAML::ScalarStyle::PLAIN
      YAML::Schema::Core.parse_scalar(probe).is_a?(String)
    end

    # Write **char** to **io** with double-quoted scalar escapes. Unicode escapes are used for non-ASCII and ASCII control chars.
    private def escaped_char(io : IO, char : Char) : Nil
      case char
      when '"'             then io << "\\\""
      when '\\'            then io << "\\\\"
      when '\n'            then io << "\\n"
      when '\r'            then io << "\\r"
      when '\t'            then io << "\\t"
      when .ascii_control? then unicode_escape(io, char)
      when .ascii?         then io << char
      else                      unicode_escape(io, char)
      end
    end

    # Write **char** to **io** as a zero-padded hex digit `\uXXXX` (BMP) or `\UXXXXXXXX` (astral plane) unicode escape.
    private def unicode_escape(io : IO, char : Char) : Nil
      cp = char.ord
      if cp <= 0xFFFF
        io << "\\u" << cp.to_s(16).rjust(4, '0').upcase
      else
        io << "\\U" << cp.to_s(16).rjust(8, '0').upcase
      end
    end

    # Write **value** to **io** as a double-quoted scalar with folded lines indented one level past **indent**.
    #
    # Preserve each input newline with a `\n` escape.
    private def folded_string(io : IO, value : String, indent : Int32) : Nil
      io << "\"\\\n"
      continuation = indent + 1
      segments = value.split("\n")
      segments.each_with_index do |segment, i|
        continuation.times { io << "  " }
        folded_segment(io, segment)
        io << "\\n\\\n" if i < segments.size - 1
      end
      io << '"'
    end

    # Write the newline-free **segment** to **io**. Any leading space is treated as significant and is escaped so that folding preserves it.
    private def folded_segment(io : IO, segment : String) : Nil
      return if segment.empty?
      if segment.starts_with?(' ')
        io << "\\u0020"
        segment[1..].each_char { |char| escaped_char(io, char) }
      else
        segment.each_char { |char| escaped_char(io, char) }
      end
    end
  end
end

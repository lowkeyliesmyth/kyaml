require "./any"
require "./emitter"
require "./to_kyaml"

module KYAML
  # Build a KYAML value imperatively with `#mapping`, `#sequence`, `#scalar`, and `#field`.
  #
  # The builder buffers the complete value before writing it with the same formatting as `KYAML.emit`. Use `#document` to add a `---` header and trailing newline.
  class Builder
    alias Container = Hash(String, KYAML::Any) | Array(KYAML::Any)

    @root : KYAML::Any?
    @pending_key : String?

    def initialize(@io : IO)
      @stack = [] of Container
      @root = nil
      @pending_key = nil
      @document = false
    end

    # Build the root from this block with a `---` header and trailing newline.
    def document(& : ->) : Nil
      @document = true
      yield
    end

    # Build a mapping from the block's fields.
    def mapping(& : ->) : Nil
      key = take_key
      hash = {} of String => KYAML::Any
      @stack.push(hash)
      yield
      @stack.pop
      attach(KYAML::Any.new(hash), key)
    end

    # Build a sequence from the block's items.
    def sequence(& : ->) : Nil
      key = take_key
      array = [] of KYAML::Any
      @stack.push(array)
      yield
      @stack.pop
      attach(KYAML::Any.new(array), key)
    end

    # Normalize **value**, wrap it in a `KYAML::Any`, and either set it as the root or attache it to the current container.
    #
    # Consumes any pending field key. Raise `KYAML::EmitError` if the current container is a mapping and no key was supplied.
    def scalar(value) : Nil
      attach(KYAML::Any.new(KYAML.normalize(value)), take_key)
    end

    # Set the current mapping's **key** to pair with **value**, which can be a scalar or a prebuilt collection.
    def field(key : String, value) : Nil
      @pending_key = key
      scalar(value)
    end

    # Build the value for **key** in the current mapping with one `#mapping`, `#sequence`, or `#scalar` call in the block.
    def field(key : String, & : ->) : Nil
      @pending_key = key
      yield
    end

    # Write the built tree root, if any, to output.
    # :nodoc:
    def commit : Nil
      root = @root
      return if root.nil?
      if @document
        @io << "---\n"
        Emitter.new(@io).emit(root.raw)
        @io << '\n'
      else
        Emitter.new(@io).emit(root.raw)
      end
    end

    # Return and clear the pending mapping key.
    #
    # Call before yielding so nested fields can't reuse the key.
    private def take_key : String?
      key = @pending_key
      @pending_key = nil
      key
    end

    # Attach **value** to the current container,or set it as root. Mappings require an associated **key**.
    private def attach(value : KYAML::Any, key : String?) : Nil
      case container = @stack.last?
      in Nil
        @root = value
      in Hash(String, KYAML::Any)
        raise KYAML::EmitError.new("KYAML::Builder mapping value requires a field key") if key.nil?
        container[key] = value
      in Array(KYAML::Any)
        container << value
      end
    end
  end

  # Build KYAML from the block to **io**.
  def self.build(io : IO, & : Builder ->) : Nil
    builder = Builder.new(io)
    yield builder
    builder.commit
  end

  # Build KYAML from the block and return a string.
  def self.build(& : Builder ->) : String
    String.build { |io| build(io) { |builder| yield builder } }
  end
end

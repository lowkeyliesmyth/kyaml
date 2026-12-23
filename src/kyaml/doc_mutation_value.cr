require "set"
require "./owned"
require "./scalar"
require "./to_kyaml"

module KYAML
  class Doc
    # Normalize and validate a proposed value before committing a mutation op.
    private class MutationValue
      # Track the proposed normalized path value.
      @trail = Array(String | Int32).new
      # Track ancestors on the current collection being recursively walked in order to detect cycles.
      @active = Set(UInt64).new
      # Reusable temporary emission validation working area
      @probe = IO::Memory.new

      # Store the **operation** and the copied destination **path** for validation error reporting.
      def initialize(@operation : MutationOperation, @path : Array(String | Int32))
      end

      # Recursively validate the contents of **value**, including any wrapped collections.
      def build(value : KYAML::Any) : KYAML::Any
        build(value.raw)
      end

      # Normalize an integer scalar **value** of any size.
      def build(value : Int) : KYAML::Any
        scalar(value)
      end

      # Normalize a float scalar **value** of any size.
      def build(value : Float) : KYAML::Any
        scalar(value)
      end

      # Normalize a non-int, non-float scalar **value**.
      def build(value : Bool | String | Symbol | Char?) : KYAML::Any
        scalar(value)
      end

      # Normalize a scalar **value**, rejecting any invalid KYAML conversion and emission failures.
      #
      # Plain `Int` and `Float` types can't be in a union restriction yet, so both overloads funnel here.
      private def scalar(value) : KYAML::Any
        raw = KYAML.normalize(value).as(Owned::Leaf)

        if raw.is_a?(String) && !raw.valid_encoding?
          invalid("String is not valid UTF8")
        end

        Scalar.float(probe, raw) if raw.is_a?(Float64)
        KYAML::Any.new(raw)
      rescue ex : OverflowError | EmitError
        invalid(ex.message || "Invalid scalar", ex)
      end

      # Copy and normalize each element in **value**.
      def build(value : Array) : KYAML::Any
        within(value.object_id) do
          items = value.map_with_index do |item, idx|
            @trail << idx
            child = build(item)
            @trail.pop
            child
          end

          KYAML::Any.new(items)
        end
      end

      # Copy **value** in iteration order and reject keys that normalize to the same string.
      def build(value : Hash) : KYAML::Any
        within(value.object_id) do
          result = {} of String => KYAML::Any

          value.each do |k, item|
            text = k.to_s
            @trail << text

            invalid("Duplicate normalized key") if result.has_key?(text)
            invalid("Key is not valid UTF8") unless text.valid_encoding?

            Scalar.key(probe, text)
            result[text] = build(item)
            @trail.pop
          end

          KYAML::Any.new(result)
        end
      end

      # Clear and return an empty buffer to prep for the next validation emission check.
      private def probe : IO::Memory
        @probe.clear
        @probe
      end

      # Visit the collection's **id** entry. Allow copies of shared children and reject circular references.
      private def within(id : UInt64, & : -> KYAML::Any) : KYAML::Any
        invalid("Cyclic value") unless @active.add?(id)

        result = yield
        @active.delete(id)
        result
      end

      # Report **message** and an optional originating **cause** at the current location within the proposed value.

      private def invalid(message : String, cause : Exception? = nil) : NoReturn
        raise InvalidMutationValueError.new(
          @operation,
          @path,
          @trail,
          message,
          cause
        )
      end
    end
  end
end

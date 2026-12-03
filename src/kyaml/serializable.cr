require "yaml"
require "./any"
require "./builder"
require "./error"

# Configure a field's KYAML key, exclusion, converter, null emission, or presence tracking.
annotation KYAML::Field
end

module KYAML
  # Mixin module that gives a class or struct the ability to de/serialize KYAML.
  # Include in the class or struct to get `.from_kyaml` and `#to_kyaml` methods for reading and writing mappings.
  #
  # Fields are written in declaration order. Use `KYAML::Field` to override the defaults for individual fields.
  module Serializable
    # Set `emit_nulls: true` to include nil fields unless they are marked `ignore: true`.
    annotation Options
    end

    macro included
      # Construct an instance from the parsed K/YAML **node** tree using the active **ctx** parse context.
      def self.new(ctx : YAML::ParseContext, node : YAML::Nodes::Node)
        instance = allocate
        instance.initialize(__kyaml_ctx: ctx, __kyaml_node: node)
        GC.add_finalizer(instance) if instance.responds_to?(:finalize)
        instance
      end

      # Give each subclass a field-reading constructor so discriminator dispatch does not recurs into itself.
      macro inherited
        def self.new(ctx : YAML::ParseContext, node : YAML::Nodes::Node)
          instance = allocate
          instance.initialize(__kyaml_ctx: ctx, __kyaml_node: node)
          GC.add_finalizer(instance) if instance.responds_to?(:finalize)
          instance
        end
      end

      # Parse and read K/YAML text from **input** into an instance.
      #
      # Raise a if the root node is missing.
      def self.from_kyaml(input : String | IO)
        ctx = YAML::ParseContext.new
        nodes = YAML::Nodes.parse(input)
        root = nodes.nodes.first?
        raise KYAML::ParseError.new("empty KYAML doc") if root.nil?
        new(ctx, root)
      end


      # Field-reading macro-generated initializer.
      #
      # Initialize fields from the annotated mapping via the field types' **node** using the **ctx** parse context and any field converters.
      #
      # Raise a ParseError if the **node** is not a mapping or a required field is missing.
      def initialize(*, __kyaml_ctx ctx : YAML::ParseContext, __kyaml_node node : YAML::Nodes::Node)
        {% verbatim do %}
        {% begin %}
          mapping = node.as?(YAML::Nodes::Mapping)
          if mapping.nil?
            raise KYAML::ParseError.new("expected a KYAML mapping to deserialize {{ @type }}, got #{node.class}")
          end

          {% for ivar in @type.instance_vars %}
           {% ann = ivar.annotation(::KYAML::Field) %}
           {% unless ann && ann[:ignore] %}
             %found{ivar.id} = false
             %value{ivar.id} = nil
           {% end %}
          {% end %}

          mapping.each do |k_node, v_node|
            next unless k_node.is_a?(YAML::Nodes::Scalar)
            case k_node.value
            {% for ivar in @type.instance_vars %}
              {% ann = ivar.annotation(::KYAML::Field) %}
              {% unless ann && ann[:ignore] %}
                {% kyaml_key = (ann && ann[:key]) || ivar.stringify %}
                when {{ kyaml_key }}
                  %found{ivar.id} = true
                  {% if ann && ann[:converter] %}
                    %value{ivar.id} = {{ ann[:converter] }}.from_kyaml(ctx, v_node)
                  {% else %}
                    %value{ivar.id} = {{ ivar.type }}.new(ctx, v_node)
                  {% end %}
              {% end %}
            {% end %}
            else
              on_unknown_kyaml_attribute(ctx, k_node.value, k_node, v_node)
            end
          end

          {% for ivar in @type.instance_vars %}
            {% ann = ivar.annotation(::KYAML::Field) %}
            {% if ann && ann[:ignore] %}
              {% unless ivar.has_default_value? || ivar.type.nilable? %}
                {% raise "KYAML::Field(ignore: true) on '#{ivar.name}' of #{@type} needs a default or nilable type" %}
              {% end %}
            {% else %}
              if %found{ivar.id}
                @{{ ivar.id }} = %value{ivar.id}.as({{ ivar.type }})
              else
                {% unless ivar.has_default_value? || ivar.type.nilable? %}
                  raise KYAML::ParseError.new("missing required KYAML field for {{ @type }}", mapping.start_line)
                {% end %}
              end
              # presence: record the doc key when it was present in the input.
              # Runs in this method body, which is the only scope where @type.instance_vars is available, so no per-field accessor is generated at type scope.
              {% if ann && ann[:presence] %}
                {% kyaml_key = (ann && ann[:key]) || ivar.stringify %}
                kyaml_presence << {{ kyaml_key }} if %found{ivar.id}
              {% end %}
            {% end %}
          {% end %}
        {% end %}
      {% end %}
      after_initialize
      end
    end

    # Write this object's mapping to a KYAML **builder**.
    #
    # Use configured keys and converters, including honoring `@[KYAML::Field(key:)]` rename actions. Omit ignored fields and nil fields unless `emit_null` or `emit_nulls` is enabled.
    def to_kyaml(builder : KYAML::Builder) : Nil
      builder.mapping do
        {% begin %}
        {% options = @type.annotation(::KYAML::Serializable::Options) %}
        {% emit_nulls = options && options[:emit_nulls] %}
        {% for ivar in @type.instance_vars %}
          {% ann = ivar.annotation(::KYAML::Field) %}
          {% unless ann && ann[:ignore] %}
            {% key = (ann && ann[:key]) || ivar.stringify %}
            {% if (ann && ann[:emit_null]) || emit_nulls %}
              # emit_null (field) / Options(emit_nulls) (type): always emit, even when nil
              builder.field({{ key }}) do
                {% if ann && ann[:converter] %}
                  {{ ann[:converter] }}.to_kyaml(@{{ ivar.id }}, builder)
                {% else %}
                  @{{ ivar.id }}.to_kyaml(builder)
                {% end %}
              end
            {% else %}
              unless @{{ ivar.id }}.nil?
                builder.field({{ key }}) do
                  {% if ann && ann[:converter] %}
                    {{ ann[:converter] }}.to_kyaml(@{{ ivar.id }}, builder)
                  {% else %}
                    @{{ ivar.id }}.to_kyaml(builder)
                  {% end %}
                end
              end
           {% end %}
          {% end %}
        {% end %}
      {% end %}
        on_to_kyaml(builder)
      end
    end

    # Write this object as KYAML to **io**.
    def to_kyaml(io : IO) : Nil
      KYAML.build(io) { |bld| to_kyaml(bld) }
    end

    # Return this object as KYAML text.
    def to_kyaml : String
      String.build { |io| to_kyaml(io) }
    end

    # Access the set of input keys recorded for fields marked `@[KYAML::Field(presence: true)]`.
    @[KYAML::Field(ignore: true)]
    getter kyaml_presence = Set(String).new

    # Check whether the input contained the tracked **key**, using its configured name even if its value was null.
    #
    # Only meaningful for fields declared with `@[KYAML::Field(presence: true)]`
    def kyaml_present?(key : String) : Bool
      kyaml_presence.includes?(key)
    end

    # Hook invoked at the end of deserialization, which is after all fields are assigned.
    #
    # Override to compute derived values or validate fields after deserialization assigns them.
    protected def after_initialize
    end

    # Override to add entries to the open mapping in **builder** after the declared fields.
    #
    # Exists so that `KYAML::Serializable::Unmapped` can override it to append captured unknown keys so they don't get lost in a round-trip.
    protected def on_to_kyaml(builder : KYAML::Builder) : Nil
    end

    # Override hook to act on a scalar **key** that does not match a readable field.
    # Use **key_node** for the key's source location and **ctx** to deserialize **value_node**.
    #
    # The default lenient mode ignores unknown keys. Include `Strict` to reject them or `Unmapped` to retain them.
    protected def on_unknown_kyaml_attribute(
      ctx : YAML::ParseContext,
      key : String,
      key_node : YAML::Nodes::Node,
      value_node : YAML::Nodes::Node,
    ) : Nil
    end

    # Choose a concrete subtype from **mapping** using the input key **field**'s scalar value.
    #
    # Use in a base type that includes `KYAML::Serializable` and pass in a hash or named tuple literal. Deserialization fails if the discriminator is missing, is not scalar, or is not included in **mapping**.
    #
    # ```
    # abstract class Shape
    #   include KYAML::Serializable
    #   use_kyaml_discriminator "kind", {circle: Circle, rectangle: Rectangle}
    #   property kind : String
    # end
    # ```
    macro use_kyaml_discriminator(field, mapping)
    {% unless mapping.is_a?(HashLiteral) || mapping.is_a?(NamedTupleLiteral) %}
      {% mapping.raise "mapping arg must be a HashLiteral or NamedTupleLiteral, not #{mapping.class_name.id}" %}
    {% end %}

      # Construct the subtype selected by the discriminator in **node** using the active parse context **ctx**.
      #
      # Raise a ParseError if the node is not a mapping or its discriminator is missing, is not scalar, or isn't recognized.
      def self.new(ctx : YAML::ParseContext, node : YAML::Nodes::Node)
        node_mapping = node.as?(YAML::Nodes::Mapping)
        if node_mapping.nil?
          raise KYAML::ParseError.new("expected a KYAML mapping to deserialize {{ @type }}")
        end

        discriminator = nil
        node_mapping.each do |k_node, v_node|
          next unless k_node.is_a?(YAML::Nodes::Scalar)
          next unless k_node.value == {{ field.id.stringify }}
          unless v_node.is_a?(YAML::Nodes::Scalar)
            raise KYAML::ParseError.new("KYAML discriminator field {{ field.id }} must be a scalar")
          end
          discriminator = v_node.value
          break
        end

        if discriminator.nil?
          raise KYAML::ParseError.new("missing KYAML discriminator field {{ field.id }}")
        end

        case discriminator
        {% for k, v in mapping %}
          when {{ k.id.stringify }} then {{ v.id }}.new(ctx, node)
        {% end %}
        else
          raise KYAML::ParseError.new("unknown KYAML discriminator value '#{discriminator}' for {{ field.id }}")
        end
      end
    end

    # Include alongside `KYAML::Serializable` to reject unknown scalar keys during deserialization.
    module Strict
      protected def on_unknown_kyaml_attribute(
        ctx : YAML::ParseContext,
        key : String,
        key_node : YAML::Nodes::Node,
        value_node : YAML::Nodes::Node,
      ) : Nil
        raise KYAML::ParseError.new("unknown KYAML attribute: #{key}", key_node.start_line)
      end
    end

    # Include alongside `KYAML::Serializable` to store entries with unknown scalar keys in `#kyaml_unmapped` and write them back on serialization.
    module Unmapped
      @[KYAML::Field(ignore: true)]
      property kyaml_unmapped = Hash(String, KYAML::Any).new

      protected def on_unknown_kyaml_attribute(
        ctx : YAML::ParseContext,
        key : String,
        key_node : YAML::Nodes::Node,
        value_node : YAML::Nodes::Node,
      ) : Nil
        kyaml_unmapped[key] = KYAML::Any.new(ctx, value_node)
      end

      # Write the stored unknown key entries in `#kyaml_unmapped` to the open mapping in **builder**.
      protected def on_to_kyaml(builder : KYAML::Builder) : Nil
        kyaml_unmapped.each do |k, v|
          builder.field(k, v)
        end
      end
    end
  end
end

# Builder-dispatch: how an arbitrary value emits itself into a KYAML Builder.
# `Serializable` types override `#to_kyaml(builder)` with their generated mappings, everything else falls through to these defaults.

class Object
  # Write this value to **builder**.
  def to_kyaml(builder : KYAML::Builder) : Nil
    builder.scalar(self)
  end
end

class Array
  # :ditto:
  def to_kyaml(builder : KYAML::Builder) : Nil
    # builder.sequence { each { |elem| elem.to_kyaml(builder) } }
    builder.sequence do
      each do |elem|
        elem.to_kyaml(builder)
      end
    end
  end
end

class Hash
  # :ditto:
  def to_kyaml(builder : KYAML::Builder) : Nil
    builder.mapping do
      each do |k, v|
        builder.field(k.to_s) do
          v.to_kyaml(builder)
        end
      end
    end
  end
end

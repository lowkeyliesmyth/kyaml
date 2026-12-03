require "yaml"
require "./error"

# :nodoc:
module KYAML::Validator
  extend self

  # Validate the YAML value rooted at **node** against KYAML rules. Stop and raise at the first violation.
  #
  # Non-scalar mapping keys raise `KYAML::NonStringKeyError` in both lenient and strict mode. In **strict** mode, non-flow collections, literal (`|`) or folded (`>`) scalars, explicit tags, anchors, and aliases also raise `KYAML::StrictError`.
  def validate(node : YAML::Nodes::Node, strict : Bool = false) : Nil
    case node
    when YAML::Nodes::Alias
      check_alias(node) if strict
    when YAML::Nodes::Scalar
      if strict
        check_anchor_and_tag(node)
        check_scalar_style(node)
      end
    when YAML::Nodes::Sequence
      if strict
        check_anchor_and_tag(node)
        check_sequence_style(node)
      end
      node.each { |child| validate(child, strict) }
    when YAML::Nodes::Mapping
      if strict
        check_anchor_and_tag(node)
        check_mapping_style(node)
      end
      node.each do |k, v|
        # The only real lenient-mode check is triggered here
        check_string_key(k)
        validate(k, strict)
        validate(v, strict)
      end
    end
  end

  # Mapping **key**s must always be scalars across both lenient- and strict-modes.
  #
  # Otherwise raise a `KYAML::NonStringKeyError`.
  private def check_string_key(key : YAML::Nodes::Node) : Nil
    return if key.is_a?(YAML::Nodes::Scalar)
    raise NonStringKeyError.new(
      "Mapping key must be a scalar, got #{key.class.name.split("::").last}",
      key.start_line,
      key.start_column,
    )
  end

  private def check_alias(node : YAML::Nodes::Alias) : Nil
    raise AliasError.new(
      "Aliases are not allowed in KYAML strict mode",
      node.start_line,
      node.start_column,
    )
  end

  private def check_anchor_and_tag(node : YAML::Nodes::Node) : Nil
    if node.anchor
      raise AnchorError.new(
        "Anchors are not allowed in KYAML strict mode",
        node.start_line,
        node.start_column,
      )
    end
    if tag = node.tag
      raise ExplicitTagError.new(
        "YAML tag '#{tag}' is not allowed in KYAML strict mode",
        node.start_line,
        node.start_column,
      )
    end
  end

  private def check_scalar_style(node : YAML::Nodes::Scalar) : Nil
    # return unless node.style.literal? || node.style.folded?
    if node.style.literal? || node.style.folded?
      raise BlockStyleError.new(
        "Block scalar style #{node.style} is not allowed in KYAML strict mode",
        node.start_line,
        node.start_column,
      )
    end
  end

  private def check_sequence_style(node : YAML::Nodes::Sequence) : Nil
    # return if node.style.flow?
    unless node.style.flow?
      raise BlockStyleError.new(
        "Block-style sequence is not allowed in KYAML strict mode",
        node.start_line,
        node.start_column,
      )
    end
  end

  private def check_mapping_style(node : YAML::Nodes::Mapping) : Nil
    # return if node.style.flow?
    unless node.style.flow?
      raise BlockStyleError.new(
        "Block-style mapping is not allowed in KYAML strict mode",
        node.start_line,
        node.start_column,
      )
    end
  end
end

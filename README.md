# KYAML

A Crystal implementation of KYAML (Kubernetes YAML), a less ambiguous YAML subset as specified in [KEP-5295](https://github.com/kubernetes/enhancements/blob/master/keps/sig-cli/5295-kyaml/README.md). This shard parses and emits KYAML in Crystal, with support for preserving comments, type-safe de/serialization, and an imperative doc builder.

## What is KYAML?

KYAML is a stricter subset of YAML designed to address some of its shortcomings while still staying easy to use:

- **Not whitespace-sensitive**: Uses flow-style `{}` and `[]` for mappings and sequences instead of treating all leading whitespace as significant. Never get lost in indentation hell again!
- **Still allows comments**: Unlike JSON, but like YAML. Because it _is_ YAML.
- **Allows trailing commas**: For easier editing and cleaner diffs.

- **Unambiguous strings**: Always double-quote value strings to sidestep unexpected implicit typing surprises like the "Norway bug" (`NO` getting treated as `false`).
- **Plain keys where it's safe**: Ambiguous keys like `no`, `true`, and `null` get quoted, and so do non-plaintext keys like `foo bar` or `a:b`.

```yaml
---
{
  apiVersion: "v1",
  kind: "Service",
  metadata: {
    name: "my-service",
    labels: {
      app: "myapp",
    },
  },
  spec: {
    ports: [{
      port: 80,
      targetPort: 9376,
    }],
  },
}
```

Every KYAML doc is a valid YAML doc, so existing YAML tooling can still consume it! 
But take a look at [Strict-mode input validation](#strict-mode-input-validation) if you're trying to be hardcore. 

So let's compare KYAML's features to our good ole friends YAML and JSON: 

| Feature | YAML | JSON | KYAML |
|---|---|---|---|
| Comments | Yes | No | Yes! |
| Trailing commas | Yes | No | Yes! |
| Key quoting required | No | Yes | No! |
| Whitespace sensitive | Yes | No | No! |
| String value quoting | Optional | Required | Required |
| Flow-style brackets | Optional | Required | Required |
| Can mistakenly treat strings as booleans | Yes | No | No! |
| Not-HCL | Yes | Yes | Yes! |

## Installation

Add the dependency to your `shard.yml`:

```yaml
dependencies:
  kyaml:
    github: lowkeyliesmyth/kyaml
```

Run `shards install`

## Quick Start

### Parsing

`KYAML.parse` returns a `KYAML::Any` you can traverse similar to `YAML::Any`. Mapping keys are strings, and YAML timestamps and binary scalars are stored as scalar text strings. Use `KYAML.parse_doc` instead if you need comments.

```crystal
require "kyaml"

doc = KYAML.parse(<<-KYAML)
  {
      name: "foo",
      port: 8080,
      tags: ["web", "api"]
  }
  KYAML

doc["name"].as_s # => "foo"
doc["port"].as_i # => 8080
doc["tags"][0].as_s # => "web"
```

### Emitting

`KYAML.emit` and `#to_kyaml` render supported Crystal scalars, arrays, hashes, and `KYAML::Any` values as bare KYAML, without a `---` doc header. Classes and structs that include `KYAML::Serializable` get a generated `#to_kyaml` method.

```crystal
{"name" => "foo", "ports" => [80, 443]}.to_kyaml
# {
#   name: "foo",
#   ports: [
#     80,
#     443,
#   ],
# }
```
### Collection Bracket Cuddling
KYAML vertically compresses or *cuddles* collection brackets together where possible, like `[{` and `}, [`. Brackets are only cuddled when every item in the sequence is a mapping or another sequence, and comments on the items or at the end of the sequence prevent cuddling.

For example, `KYAML.emit(KYAML.parse("[{a: 1}, [2]]"))` emits:

```yaml
[{
  a: 1,
}, [
  2,
]]
``` 

### Type-safe serialization

Include `KYAML::Serializable` for typed round-trips, mirroring stdlib's `YAML::Serializable`:

```crystal
struct Service
  include KYAML::Serializable

  @[KYAML::Field(key: "apiVersion")]
  property api_version : String
  property name : String
  property port : Int32 = 80
end

svc = Service.from_kyaml(%({ apiVersion: "v1", name: "foo"}))

svc.api_version # => "v1"
svc.name # => "foo"
svc.to_kyaml # => {
             #      apiVersion: "v1",
             #      name: "foo",
             #      port: 80,
             #    }
```

Supported field annotations:
- `key:`
- `ignore:`
- `converter:`
- `emit_null:`
- `presence:`

Type-level:
- `@[KYAML::Serializable::Options(emit_nulls: true)]`


Mix in `KYAML::Serializable::Strict` to reject unknown keys or `KYAML::Serializable::Unmapped` to capture them in `#kyaml_unmapped`.

Polymorphic types use `use_kyaml_discriminator`.

Go take a look at the specs for more usage examples.

### Docs and comment processing
You know what's actually pretty nice about YAML? Comments, baby.

We got 'em, we track 'em, we keep 'em, but we might move them around a bit. `parse_doc` and `emit_doc` retain comment content and references across a round-trip, even if their layout changes to fit KYAML cuddling and structure.
But rest assured, KYAML keeps supported comments with the parts of the doc they describe, even when it changes the layout.

Use `KYAML.parse_doc` to read a `KYAML::Doc`. Use `KYAML.emit_doc(doc)` or `doc.to_kyaml` to write it out with supported comments preserved.

```crystal
doc = KYAML.parse_doc(<<-KYAML)
# service definition
{
  name: "web", # public name
}
KYAML

puts KYAML.emit_doc(doc) # both comments are preserved in output. pinky-swear.
# # service definition
# ---
# {
#   name: "web", # public name
# }

```

That being said, there are a few exceptions. A doc with duplicate keys, YAML merges or an unsupported comment placement will omit them from output. If every comment can't be safely assigned to an owner part of the doc, you can still read and emit the doc but managed mutation edit operations will fail and the doc is classified as "uneditable". 

### Editing docs with comments
So let's say you want to do more than just convert a YAML file to KYAML. We've got some managed mutation operations that make sure comments move with their owners. For example here we rename a ConfigMap key, change its value, and remove a temporary setting.

```crystal
require "kyaml"

doc = KYAML.parse_doc(<<-YAML)
  # web settings
  ---
  kind: ConfigMap
  data:
    old.host: internal # service address
    debug: "false" # temporary
  YAML

doc.rename({"data", "old.host"}, "api.host") # => true
doc.set({"data", "api.host"}, "web")         # => true
doc.delete({"data", "debug"})                # => true
doc.delete({"data", "debug"})                # => false

output = KYAML.emit_doc(doc)
puts output

reparsed = KYAML.parse_doc(output)
reparsed.root["data"]["api.host"].as_s # => "web"
```

And the final result:

```yaml
# web settings
---
{
  kind: "ConfigMap",
  data: {
    api.host: "web", # service address
  },
}
```

Use `set` to replace a sequence element and `delete` to remove it. After deletion, the next element shifts into its place. A string like `"0"` selects a literal, case-sensitive mapping key and an `Int32` like `0` selects a sequence element through its zero-based index.

```crystal
doc = KYAML.parse_doc("{ports: [80, 8443]}")

doc.set({"ports", 0}, 443) # => true. ports is now [443, 8443]
doc.delete({"ports", 0})   # => true. ports is now [8443]
```

Use `append` to add data to the end of an existing collection. Pass in the path to identify the target collection to append to, or pass in an empty path to target the doc root.

```crystal
doc = KYAML.parse_doc("{ports: [80]}")

doc.append({"ports"}, 443)                                 # => true
doc.append([] of String, {"replicas" => 3, "name" => "web"}) # => true
```

### Imperative builder

Build a KYAML doc imperatively right in crystal without an intermediate object. `KYAML.build` buffers the complete value before writing out the snippet. 

```crystal
KYAML.build do |k|
  k.mapping do
    k.field("name", "foo")
    k.field("ports") do
      k.sequence do
        k.scalar(80)
        k.scalar(443)
      end
    end
  end
end
```

Wrap the root in a `builder.document` if you want the full doc `---` header and tail newline.

### Multiple docs

Use `KYAML.parse_all` if you don't care about comments. Or `KYAML.parse_all_docs` if you do.

```crystal
KYAML.parse_all(input) do |doc|
  puts doc["kind"]
end
```

### Strict-mode input validation

By default parsing runs in lenient mode so any valid YAML is accepted, including block-style. This lets you read existing YAML and convert it at emission time to KYAML.

Be careful though, because parsing successfully doesn't necessarily guarantee success at emission time. For example, YAML's `.inf` and `.nan` can be parsed, but those non-finite values raise at emission time.

Pass in `strict: true` to reject non-conforming KYAML constructs like block-style collections, `|` and `>` block scalars, anchors, aliases, and explicit tags with a `KYAML::StrictError`.

```crystal
KYAML.parse(input, strict: true)
```

### Output
String values and quoted keys are ASCII safe. `"` and `\` are escaped, and common whitespace uses named escapes (`\n`, `\r`, `\t`).  ASCII control characters and non-ASCII Unicode characters are rendered as `\uXXXX` (BMP) /`\UXXXXXXXX` (astral plane).

```crystal
KYAML.emit({"desc" => "line one\nline two\n  indented"})
# {
#   desc: "\
#     line one\n\
#     line two\n\
#     \u0020 indented",
# }
```

## Development

```bash
# Run spec tests
task spec

# Run the Ameba linter
task lint

# Format code
crystal tool format

# Run a specific test file
crystal spec spec/any_spec.cr
```

## Contributing

1. Fork it (<https://github.com/lowkeyliesmyth/kyaml/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request with a description following [Conventional Commits](https://www.conventionalcommits.org/).

## License

MIT License - see [LICENSE](LICENSE) for details.

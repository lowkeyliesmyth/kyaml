# Access compile-time build metadata for the KYAML shard.
module KYAML
  # Identify the shard version reported by `shards version`.
  VERSION    = {{ `shards version #{__DIR__}/..`.stringify.chomp }}
  BUILD_DATE = {{ `date +%F`.stringify.chomp }}
  BUILD_HASH = {{ `git rev-parse HEAD`.stringify[0...8] }}
end

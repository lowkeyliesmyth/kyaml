require "./any"
require "yaml"

# Store a YAML comment's **text** and the original one-based **line** and **column** coordinates of that comment's location marker.
#
# These coordinates only describe the original source location.
struct KYAML::Comment
  getter text : String
  getter line : Int32
  getter column : Int32

  def initialize(@text : String, @line : Int32, @column : Int32)
  end
end

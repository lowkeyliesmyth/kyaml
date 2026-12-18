module CompatibilityFixtures
  DIR = File.join(__DIR__, "fixtures", "compatibility")

  # Read the original YAML for **name**, including invalid inputs.
  def self.input(name : String) : String
    File.read(File.join(DIR, "v0.3.x", "#{name}.input.yaml"))
  end

  # Read the current expected bytes for **name** independently of the historical output.
  def self.output(name : String) : String
    File.read(File.join(DIR, "current", "#{name}.output.kyaml"))
  end
end

# Use the same expected bytes for repeated-key diagnostics and compatibility checks.
def repeated_key_output(name : String) : String
  CompatibilityFixtures.output(name)
end

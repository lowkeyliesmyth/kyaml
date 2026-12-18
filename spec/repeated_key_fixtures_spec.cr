# Return canonical output for repeated-key fixtures while retaining the historical compatibility files.
def repeated_key_output(name : String) : String
  case name
  when "duplicate-commented-key"
    <<-KYAML
      ---
      {
        target: "new", # winning dupe
        keep: true, # keep
      }

      KYAML
  when "duplicate-commented-subtree"
    <<-KYAML
      ---
      {
        # winning subtree
        target: {
          new: 2,
        },
        keep: true,
      }

      KYAML
  when "colliding-commented-scalar-keys"
    <<-KYAML
      ---
      {
        "1": "new", # winning
        keep: true,
      }

      KYAML
  else
    File.read(File.join(__DIR__, "fixtures", "compatibility", "v0.3.x", "#{name}.output.kyaml"))
  end
end

require "./spec_helper"

# Capture the observable state of a doc and its isolated clone.
def mutation_snapshot(doc : KYAML::Doc)
  copy = doc.clone
  {doc.root, doc.comments, doc.to_kyaml, copy.root, copy.comments, copy.to_kyaml}
end

# Represent a caller-supplied path whose second segment is missing and can't be retrieved.
class FailingMutationPath
  include Indexable(String)

  def initialize(@failure : Exception)
  end

  def size : Int32
    2
  end

  def unsafe_fetch(index : Int) : String
    return "missing" if index == 0

    raise @failure
  end
end

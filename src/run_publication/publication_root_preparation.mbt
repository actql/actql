///|
priv enum PublicationRootPhase {
  Begin
  DefinitionKinds(Int32)
  ArtifactKinds(Int32)
  References
  Names(Int32, Int32, Int32)
  Counts
  Missing(Int32, Int32, Int32)
  Foreign(Int32, Int32, Int32)
  Definition(Int32)
  Artifact(Int32, Int32, Int32, Int32)
  Binding(Int32, Int32)
  Result(Int32, Int32, Int32, Int32)
  Wire(Int32, String, EvidenceStreamPreparation)
  Done
}

///|
priv trait PublicationContractList {
  fn publication_count(Self) -> Int32
  fn publication_at(Self, Int32) -> PublicationContract
}

///|
impl PublicationContractList for Array[PublicationContract] with fn publication_count(
  self,
) {
  self.length()
}

///|
impl PublicationContractList for Array[PublicationContract] with fn publication_at(
  self,
  index,
) {
  self[index]
}

///|
impl PublicationContractList for ArrayView[PublicationContract] with fn publication_count(
  self,
) {
  self.length()
}

///|
impl PublicationContractList for ArrayView[PublicationContract] with fn publication_at(
  self,
  index,
) {
  self[index]
}

///|
priv struct PublicationRootPreparation[List] {
  mut inputs : PublicationRootInputs[List]?
  mut results : @json.FrozenArray[(String, @json.CanonicalValue)]?
  max_workspace : Int32
  mut phase : PublicationRootPhase
  mut peak : Int32
  mut closed : Bool
}

///|
priv struct PublicationRootInputs[List] {
  run_definition : PublicationContract
  invocation : PublicationContract
  definitions : List
  artifacts : List
  manifest : PublicationContract
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
fn[List] start_publication_root_preparation(
  inputs : PublicationRootInputs[List],
  max_workspace : Int32,
) -> PublicationRootPreparation[List] {
  {
    inputs: Some(inputs),
    results: None,
    max_workspace,
    phase: Begin,
    peak: 12,
    closed: false,
  }
}

///|
fn[List : PublicationContractList] root_name(
  inputs : PublicationRootInputs[List],
  index : Int32,
) -> String? {
  contract_string(inputs.definitions.publication_at(index), "result_name")
}

///|
fn[List : PublicationContractList] PublicationRootPreparation::step(
  self : PublicationRootPreparation[List],
) -> Result[Unit, RunEvidenceChainIssue] {
  let inputs = self.inputs.unwrap()
  match self.phase {
    Begin => {
      if self.max_workspace < 12 {
        return Err(EvidenceEncoding)
      }
      for
        (actual, expected) in [
          (inputs.run_definition.name, "run_definition"),
          (inputs.invocation.name, "run_invocation"),
          (inputs.manifest.name, "result_manifest"),
        ] {
        if actual != expected {
          return Err(EvidenceRoot(ChainWrongContract(expected)))
        }
      }
      self.phase = DefinitionKinds(0)
    }
    DefinitionKinds(index) =>
      if index == inputs.definitions.publication_count() {
        self.phase = ArtifactKinds(0)
      } else if inputs.definitions.publication_at(index).name !=
        "result_definition" {
        return Err(EvidenceRoot(ChainWrongContract("result_definition")))
      } else {
        self.phase = DefinitionKinds(index + 1)
      }
    ArtifactKinds(index) =>
      if index == inputs.artifacts.publication_count() {
        self.phase = References
      } else if inputs.artifacts.publication_at(index).name != "result_artifact" {
        return Err(EvidenceRoot(ChainWrongContract("result_artifact")))
      } else {
        self.phase = ArtifactKinds(index + 1)
      }
    References => {
      if contract_string(inputs.run_definition, "invocation_template_cid") !=
        contract_string(inputs.invocation, "invocation_template_cid") {
        return Err(EvidenceRoot(ChainInvocationTemplateMismatch))
      }
      if contract_string(inputs.manifest, "run_definition_cid") !=
        Some(inputs.run_definition.identity) {
        return Err(EvidenceRoot(ChainRunDefinitionMismatch))
      }
      if contract_string(inputs.manifest, "invocation_cid") !=
        Some(inputs.invocation.identity) {
        return Err(EvidenceRoot(ChainInvocationMismatch))
      }
      guard @json.object_field(inputs.manifest.value, "results")
        is Some(@json.Object(results)) else {
        return Err(EvidenceRoot(ChainEncoding))
      }
      self.results = Some(results)
      self.phase = Names(0, 0, 0)
    }
    Names(index, prior, offset) =>
      if index == inputs.definitions.publication_count() {
        self.phase = Counts
      } else {
        guard root_name(inputs, index) is Some(name) else {
          return Err(EvidenceRoot(ChainEncoding))
        }
        if prior == index {
          self.phase = Names(index + 1, 0, 0)
        } else {
          let (comparison, next, _) = @canonical.compare_utf16_fragment(
            name,
            root_name(inputs, prior).unwrap(),
            offset,
            64,
          )
          self.phase = match comparison {
            None => Names(index, prior, next)
            Some(0) => return Err(EvidenceRoot(ChainDuplicateResult(name)))
            Some(_) => Names(index, prior + 1, 0)
          }
        }
      }
    Counts => {
      let count = @json.array_count(self.results.unwrap())
      self.phase = if count != inputs.definitions.publication_count() ||
        inputs.artifacts.publication_count() !=
        inputs.definitions.publication_count() {
        Missing(0, 0, 0)
      } else {
        Foreign(0, 0, 0)
      }
    }
    Missing(index, result, offset) =>
      if index == inputs.definitions.publication_count() {
        return Err(EvidenceRoot(ChainArtifactMismatch("inventory")))
      } else {
        let name = root_name(inputs, index).unwrap()
        guard @json.array_at(self.results.unwrap(), result) is Some((other, _)) else {
          return Err(EvidenceRoot(ChainMissingResult(name)))
        }
        let (comparison, next, _) = @canonical.compare_utf16_fragment(
          name, other, offset, 64,
        )
        self.phase = match comparison {
          None => Missing(index, result, next)
          Some(0) => Missing(index + 1, 0, 0)
          Some(_) => Missing(index, result + 1, 0)
        }
      }
    Foreign(result, index, offset) =>
      if result == @json.array_count(self.results.unwrap()) {
        self.phase = Definition(0)
      } else {
        let name = @json.array_at(self.results.unwrap(), result).unwrap().0
        if index == inputs.definitions.publication_count() {
          return Err(EvidenceRoot(ChainForeignResult(name)))
        }
        let (comparison, next, _) = @canonical.compare_utf16_fragment(
          name,
          root_name(inputs, index).unwrap(),
          offset,
          64,
        )
        self.phase = match comparison {
          None => Foreign(result, index, next)
          Some(0) => Foreign(result + 1, 0, 0)
          Some(_) => Foreign(result, index + 1, 0)
        }
      }
    Definition(index) =>
      if index == inputs.definitions.publication_count() {
        self.phase = Done
      } else {
        self.phase = Artifact(index, 0, -1, 0)
      }
    Artifact(definition, index, found, count) =>
      if index < inputs.artifacts.publication_count() {
        let matches = contract_string(
            inputs.artifacts.publication_at(index),
            "result_definition_cid",
          ) ==
          Some(inputs.definitions.publication_at(definition).identity)
        self.phase = Artifact(
          definition,
          index + 1,
          if matches {
            index
          } else {
            found
          },
          count + (if matches { 1 } else { 0 }),
        )
      } else if count != 1 {
        return Err(
          EvidenceRoot(
            ChainArtifactMismatch(root_name(inputs, definition).unwrap()),
          ),
        )
      } else {
        self.phase = Binding(definition, found)
      }
    Binding(definition, artifact) => {
      let value = inputs.artifacts.publication_at(artifact)
      if contract_string(value, "invocation_cid") !=
        Some(inputs.invocation.identity) {
        return Err(EvidenceRoot(ChainInvocationMismatch))
      }
      if contract_string(value, "result_definition_cid") !=
        Some(inputs.definitions.publication_at(definition).identity) {
        return Err(
          EvidenceRoot(
            ChainResultDefinitionMismatch(
              root_name(inputs, definition).unwrap(),
            ),
          ),
        )
      }
      self.phase = Result(definition, artifact, 0, 0)
    }
    Result(definition, artifact, index, offset) => {
      let name = root_name(inputs, definition).unwrap()
      guard @json.array_at(self.results.unwrap(), index)
        is Some((other, nested)) else {
        return Err(EvidenceRoot(ChainMissingResult(name)))
      }
      let (comparison, next, _) = @canonical.compare_utf16_fragment(
        name, other, offset, 64,
      )
      match comparison {
        None => self.phase = Result(definition, artifact, index, next)
        Some(0) => {
          if physical_equal(
              nested,
              inputs.artifacts.publication_at(artifact).value,
            ) &&
            publication_contract_check_limits(
              inputs.artifacts.publication_at(artifact),
              inputs.max_wire_bytes,
              inputs.max_nodes,
              inputs.max_depth,
            )
            is Ok(_) {
            self.phase = Definition(definition + 1)
            return Ok(())
          }
          if self.max_workspace - 12 < 12 {
            return Err(EvidenceEncoding)
          }
          self.phase = Wire(
            definition,
            name,
            start_evidence_stream(
              nested,
              Wire(
                publication_contract_json(
                  inputs.artifacts.publication_at(artifact),
                ),
              ),
              inputs.max_wire_bytes,
              inputs.max_nodes,
              inputs.max_depth,
              self.max_workspace - 12,
            ),
          )
        }
        Some(_) => self.phase = Result(definition, artifact, index + 1, 0)
      }
    }
    Wire(index, name, child) =>
      match child.advance(1) {
        Err(_) => return Err(EvidenceRoot(ChainEncoding))
        Ok((done, _)) => {
          self.peak = Int32::max(self.peak, 12 + child.peak)
          if done {
            if !child.finish().unwrap() {
              return Err(EvidenceRoot(ChainArtifactMismatch(name)))
            }
            self.phase = Definition(index + 1)
          }
        }
      }
    Done => ()
  }
  Ok(())
}

///|
fn[List : PublicationContractList] PublicationRootPreparation::advance(
  self : PublicationRootPreparation[List],
  quantum : Int32,
) -> Result[(Bool, Int32), RunEvidenceChainIssue] {
  if self.closed || quantum < 1 {
    return Err(EvidenceEncoding)
  }
  let mut used = 0
  while used < quantum && !(self.phase is Done) {
    match self.step() {
      Err(issue) => {
        self.cancel()
        return Err(issue)
      }
      Ok(_) => used += 1
    }
  }
  Ok((self.phase is Done, used))
}

///|
fn[List] PublicationRootPreparation::cancel(
  self : PublicationRootPreparation[List],
) -> Unit {
  if self.phase is Wire(_, _, child) {
    child.cancel()
  }
  self.inputs = None
  self.results = None
  self.phase = Done
  self.closed = true
}

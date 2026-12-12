///|
/// Maximum steps in one host publication turn.
pub const PUBLICATION_WORK_QUANTUM : Int32 = 4096

///|
priv struct CapturedRunIssuanceInputs {
  run_definition : PublicationContract
  invocation : PublicationContract
  definitions : Array[PublicationContract]
  artifacts : Array[PublicationContract]
  manifest : PublicationContract
  receipt : PublicationContract
  snapshots : Array[CapturedResultSnapshot]
  sources : Array[CapturedEffectSourceArtifact]
  local_sources : Array[CapturedLocalEffectSourceEvidence]
  advances : Array[PendingSourceStateAdvance]
  authoring : RunEvidenceValue
  models : Array[RunEvidenceValue]
  content_generations : Array[BoundContentGeneration]
  preview : EffectPreviewIdentity?
  plan_values : Array[(String, String)]
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  dependency_inventory : CapturedEffectDependencyInventory?
}

///|
priv enum CapturedRunPreparationPhase {
  Prepare
  Root(PublicationRootPreparation[Array[PublicationContract]])
  PrepareChecked
  Advances(Int32, String)
  SnapshotInventory(CapturedOrderedInventoryPreparation)
  Sources
  ModelInventory(CapturedOrderedInventoryPreparation)
  PrepareContext
  Context(EffectContextPreparation)
  Envelope(Int32)
  Emit(@json.CanonicalEmit, Int32)
  Seal(PublicationSealPreparation)
  Check(ComputationEvidenceCheck)
  Done
}

///|
/// Aggregate continuation of the original issuer. The caller retains Store
/// custody until finish transfers the checked contract; cancel retires only
/// this preparation and never releases inputs or reruns Compute.
struct CapturedRunIssuancePreparation {
  mut inputs : CapturedRunIssuanceInputs?
  mut completed : ComputationEvidenceInputs?
  max_workspace : Int32
  mut context : @json.CanonicalValue?
  mut writer : @encode.Writer?
  mut contract : PublicationContract?
  mut snapshot_inventory : Array[CapturedResultSnapshot]?
  mut source_inventory : (
    Array[CapturedEffectSourceArtifact],
    Array[CapturedLocalEffectSourceEvidence],
  )?
  mut model_inventory : Array[RunEvidenceValue]?
  mut inventory_slots : Int32
  mut phase : CapturedRunPreparationPhase
  mut live : Int32
  mut peak : Int32
  mut closed : Bool
  mut source_work : Int64
  mut wire_utf16_units : Int32
}

///|
fn start_captured_computation_preparation(
  inputs : CapturedRunIssuanceInputs,
  max_workspace : Int32,
) -> CapturedRunIssuancePreparation {
  {
    inputs: Some(inputs),
    completed: None,
    max_workspace,
    context: None,
    writer: None,
    contract: None,
    snapshot_inventory: None,
    source_inventory: None,
    model_inventory: None,
    inventory_slots: 0,
    phase: Prepare,
    live: 16,
    peak: 16,
    closed: false,
    source_work: 0L,
    wire_utf16_units: 0,
  }
}

///|
pub fn start_effect_free_captured_run(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  advances : Array[PendingSourceStateAdvance],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  content_generations~ : Array[BoundContentGeneration] = [],
) -> CapturedRunIssuancePreparation {
  start_captured_computation_preparation(
    {
      run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      receipt,
      snapshots,
      sources: [],
      local_sources: [],
      advances,
      authoring,
      models,
      content_generations,
      preview: None,
      plan_values: [],
      max_wire_bytes,
      max_nodes,
      max_depth,
      dependency_inventory: None,
    },
    max_workspace,
  )
}

///|
pub fn start_effectful_captured_run(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  sources : Array[CapturedEffectSourceArtifact],
  local_sources : Array[CapturedLocalEffectSourceEvidence],
  advances : Array[PendingSourceStateAdvance],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  preview : EffectPreviewIdentity,
  plan_values : Array[(String, String)],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  dependency_inventory~ : CapturedEffectDependencyInventory? = None,
  content_generations~ : Array[BoundContentGeneration] = [],
) -> CapturedRunIssuancePreparation {
  start_captured_computation_preparation(
    {
      run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      receipt,
      snapshots,
      sources,
      local_sources,
      advances,
      authoring,
      models,
      content_generations,
      preview: Some(preview),
      plan_values,
      max_wire_bytes,
      max_nodes,
      max_depth,
      dependency_inventory,
    },
    max_workspace,
  )
}

///|
fn CapturedRunIssuancePreparation::reserve(
  self : CapturedRunIssuancePreparation,
  count : Int32,
) -> Result[Unit, CapturedRunIssuanceIssue] {
  if count < 0 || count > self.max_workspace - self.live {
    return Err(CaptureIssuanceEncoding)
  }
  self.live += count
  self.peak = Int32::max(self.peak, self.live)
  Ok(())
}

///|
fn CapturedRunIssuancePreparation::step(
  self : CapturedRunIssuancePreparation,
  work~ : ((Int32) -> Bool)? = None,
) -> Result[Unit, CapturedRunIssuanceIssue] {
  let inputs = self.inputs.unwrap()
  match self.phase {
    Prepare => {
      if inputs.definitions.is_empty() && inputs.preview is None {
        return Err(CaptureIssuanceChain(EvidenceRoot(ChainEmptyInventory)))
      }
      if self.max_workspace < self.live {
        return Err(CaptureIssuanceEncoding)
      }
      if inputs.authoring.name != "authoring_context" {
        return Err(CaptureIssuanceWrongContract("authoring_context"))
      }
      if self.max_workspace - self.live < 12 {
        return Err(CaptureIssuanceEncoding)
      }
      self.phase = Root(
        start_publication_root_preparation(
          {
            run_definition: inputs.run_definition,
            invocation: inputs.invocation,
            definitions: inputs.definitions,
            artifacts: inputs.artifacts,
            manifest: inputs.manifest,
            max_wire_bytes: inputs.max_wire_bytes,
            max_nodes: inputs.max_nodes,
            max_depth: inputs.max_depth,
          },
          self.max_workspace - self.live,
        ),
      )
    }
    Root(child) =>
      match child.advance(1) {
        Err(issue) => return Err(CaptureIssuanceChain(issue))
        Ok((done, _)) => {
          self.peak = Int32::max(self.peak, self.live + child.peak)
          if done {
            child.cancel()
            self.phase = PrepareChecked
          }
        }
      }
    PrepareChecked => {
      if inputs.receipt.name != "run_receipt" {
        return Err(CaptureIssuanceWrongContract("run_receipt"))
      }
      guard contract_string(inputs.invocation, "observation_set_cid")
        is Some(observation_set_cid) else {
        return Err(CaptureIssuanceReferenceMismatch("observation_set_cid"))
      }
      self.phase = Advances(0, observation_set_cid)
    }
    Advances(index, observation_set_cid) =>
      if index < inputs.advances.length() {
        if evidence_string(inputs.advances[index].value, "observation_set_cid") !=
          Some(observation_set_cid) {
          return Err(CaptureIssuanceReferenceMismatch("source_state_advance"))
        }
        self.phase = Advances(index + 1, observation_set_cid)
      } else {
        guard evidence_string(inputs.receipt.value, "program_definition_cid")
          is Some(program_definition_cid) else {
          return Err(CaptureIssuanceReferenceMismatch("program_definition_cid"))
        }
        if evidence_string(inputs.authoring.value, "program_definition_cid") !=
          Some(program_definition_cid) {
          return Err(CaptureIssuanceReferenceMismatch("authoring_context"))
        }
        if self.max_workspace - self.live < 12 {
          return Err(CaptureIssuanceEncoding)
        }
        self.phase = SnapshotInventory(
          start_captured_ordered_inventory(
            Snapshots(inputs.definitions, inputs.artifacts, inputs.snapshots),
            self.max_workspace - self.live,
          ),
        )
      }
    SnapshotInventory(child) => {
      let (done, _) = match child.advance(1) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self.peak = Int32::max(self.peak, self.live + child.peak)
      if done {
        guard child.finish() is Ok(OrderedSnapshots(snapshots)) else {
          return Err(CaptureIssuanceEncoding)
        }
        match self.reserve(snapshots.length()) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        self.inventory_slots += snapshots.length()
        self.snapshot_inventory = Some(snapshots)
        self.phase = Sources
      }
    }
    Sources => {
      if !captured_issuance_work(work, self.source_work) {
        return Err(CaptureIssuanceEncoding)
      }
      // Effect-specific admission keeps its original position and semantics.
      // It is not yet an asynchronous dependency-closure preparation.
      self.source_inventory = Some(
        match prepare_captured_effect_sources(inputs) {
          Ok(sources) => sources
          Err(issue) => return Err(issue)
        },
      )
      if self.max_workspace - self.live < 12 {
        return Err(CaptureIssuanceEncoding)
      }
      self.phase = ModelInventory(
        start_captured_ordered_inventory(
          Models(inputs.receipt, inputs.models),
          self.max_workspace - self.live,
        ),
      )
    }
    ModelInventory(child) => {
      let (done, _) = match child.advance(1) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self.peak = Int32::max(self.peak, self.live + child.peak)
      if done {
        guard child.finish() is Ok(OrderedModels(models)) else {
          return Err(CaptureIssuanceEncoding)
        }
        match self.reserve(models.length()) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        self.inventory_slots += models.length()
        self.model_inventory = Some(models)
        self.phase = PrepareContext
      }
    }
    PrepareContext => {
      let (sources, local_sources) = self.source_inventory.unwrap()
      let prepared = match
        prepare_captured_context_inputs(
          inputs,
          self.snapshot_inventory.unwrap(),
          sources,
          local_sources,
          self.model_inventory.unwrap(),
          work~,
        ) {
        Ok(prepared) => prepared
        Err(issue) => return Err(issue)
      }
      let child = match
        start_effect_context_preparation(
          prepared.snapshots,
          prepared.sources,
          prepared.local_sources,
          prepared.dependencies,
          prepared.advances,
          prepared.authoring,
          prepared.models,
          prepared.preview,
          prepared.plans,
          inputs.max_wire_bytes,
          inputs.max_nodes,
          inputs.max_depth,
          self.max_workspace - self.live,
          content_generations=prepared.content_generations,
        ) {
        Ok(child) => child
        Err(issue) => return Err(issue)
      }
      self.phase = Context(child)
    }
    Context(child) =>
      match child.advance(1) {
        Err(issue) => return Err(issue)
        Ok((done, _)) => {
          self.peak = Int32::max(self.peak, self.live + child.peak)
          if done {
            self.context = Some(
              match child.finish() {
                Ok(value) => value
                Err(issue) => return Err(issue)
              },
            )
            // These detached reference arrays were held through context
            // emission. Retire them only after the child has stopped using them.
            self.snapshot_inventory.unwrap().clear()
            self.model_inventory.unwrap().clear()
            self.snapshot_inventory = None
            self.model_inventory = None
            self.source_inventory = None
            self.live -= self.inventory_slots
            self.inventory_slots = 0
            try {
              let writer = @encode.measuring_writer(
                inputs.max_wire_bytes,
                inputs.max_nodes,
                inputs.max_depth,
              )
              self.writer = Some(writer)
              @encode.begin_ordered_object(writer)
              self.phase = Envelope(0)
            } catch {
              _ => return Err(CaptureIssuanceEncoding)
            }
          }
        }
      }
    Envelope(index) => {
      let writer = self.writer.unwrap()
      try {
        if index == 6 {
          @encode.end_object(writer)
          let usage = @encode.finish_measurement_usage(writer)
          self.writer = None
          guard @json.object_with_replaced_fields(
              captured_run_envelope_template,
              [
                ("effect_context", self.context.unwrap()),
                ("receipt", inputs.receipt.value),
              ],
            )
            is Some(value) else {
            return Err(CaptureIssuanceEncoding)
          }
          self.context = None
          let child = match
            start_issued_publication_seal_preparation(
              "captured_run",
              value,
              usage,
              inputs.max_wire_bytes,
              inputs.max_nodes,
              inputs.max_depth,
              self.max_workspace - self.live,
              stream_wire=inputs.snapshots.any(snapshot => {
                snapshot.replay is Some({ stream_wire: true, .. })
              }),
            ) {
            Ok(child) => child
            Err(issue) => return Err(CaptureIssuanceContract(issue))
          }
          self.phase = Seal(child)
        } else {
          let field = match index {
            0 => "effect_context"
            1 => "encryption_required"
            2 => "receipt"
            3 => "retention_class"
            4 => "sensitivity"
            _ => "version"
          }
          // Only fixed envelope keys/scalars are emitted without a child.
          @encode.ordered_key(writer, field)
          match index {
            0 | 2 => {
              match self.reserve(1) {
                Err(issue) => return Err(issue)
                Ok(_) => ()
              }
              let value = if index == 0 {
                self.context.unwrap()
              } else {
                inputs.receipt.value
              }
              self.phase = Emit(@json.start_emit(value, writer), index + 1)
            }
            1 => {
              @encode.bool_value(writer, true)
              self.phase = Envelope(index + 1)
            }
            _ => {
              @encode.string_value(
                writer,
                match index {
                  3 => "run-evidence"
                  4 => "private"
                  _ => "actql-captured-run/0.1"
                },
              )
              self.phase = Envelope(index + 1)
            }
          }
        }
      } catch {
        _ => return Err(CaptureIssuanceEncoding)
      }
    }
    Emit(cursor, next) => {
      let before = @json.emit_pending_frames(cursor)
      match self.reserve(1) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      try {
        let done = @json.advance_emit(cursor)
        self.live += @json.emit_pending_frames(cursor) - before - 1
        if done {
          self.phase = Envelope(next)
        }
      } catch {
        _ => return Err(CaptureIssuanceEncoding)
      }
    }
    Seal(child) =>
      match child.advance(1) {
        Err(issue) => return Err(CaptureIssuanceContract(issue))
        Ok((done, _)) => {
          self.peak = Int32::max(self.peak, self.live + child.peak)
          if done {
            let contract = match child.finish() {
              Ok(contract) => contract
              Err(issue) => return Err(CaptureIssuanceContract(issue))
            }
            self.contract = Some(contract)
            self.wire_utf16_units = child.wire_utf16_units
            let check = start_computation_evidence_check(
              {
                run_definition: inputs.run_definition,
                invocation: inputs.invocation,
                definitions: inputs.definitions,
                artifacts: inputs.artifacts,
                manifest: inputs.manifest,
                receipt: inputs.receipt,
                captured_run: contract,
                dependency_inventory: inputs.dependency_inventory,
                preview: inputs.preview,
                max_wire_bytes: inputs.max_wire_bytes,
                max_nodes: inputs.max_nodes,
                max_depth: inputs.max_depth,
              },
              self.max_workspace - self.live,
            )
            // This same owner completed Root before constructing the capture.
            // Its borrowed root contracts, inventories and bounds are unchanged;
            // only the new capture still needs the remaining evidence checks.
            check.phase = PreludeAfterRoot
            self.phase = Check(check)
          }
        }
      }
    Check(child) => {
      // One synchronous canonical dependency/root preflight. Incremental
      // hash/parse/row steps are charged separately by this same continuation.
      if child.phase is Inventory {
        if !captured_issuance_work(work, 8L * self.wire_utf16_units.to_int64()) {
          return Err(CaptureIssuanceEncoding)
        }
      }
      match child.advance(1) {
        Err(issue) => return Err(CaptureIssuanceChain(issue))
        Ok((done, _)) => {
          self.peak = Int32::max(self.peak, self.live + child.peak)
          if done {
            match child.finish() {
              Err(issue) => return Err(CaptureIssuanceChain(issue))
              Ok(_) => self.phase = Done
            }
          }
        }
      }
    }
    Done => ()
  }
  Ok(())
}

///|
/// Fixed envelope members are admitted once. Each issuance replaces only the
/// two original immutable children, not authority, Run or permission facts.
let captured_run_envelope_template : @json.CanonicalValue = {
  let parsed = @source.parse_json(
    "{\"effect_context\":null,\"encryption_required\":true,\"receipt\":null,\"retention_class\":\"run-evidence\",\"sensitivity\":\"private\",\"version\":\"actql-captured-run/0.1\"}",
    { max_input_bytes: 256, max_nodes: 7, max_depth: 1, },
  ).unwrap()
  @json.from_source(parsed, 7, 1, 256) catch {
    _ => abort("Invalid captured Run envelope template")
  }
}

///|
pub fn CapturedRunIssuancePreparation::advance(
  self : CapturedRunIssuancePreparation,
  quantum : Int32,
) -> Result[(Bool, Int32), CapturedRunIssuanceIssue] {
  if self.closed || self.completed is Some(_) || quantum < 1 {
    return Err(CaptureIssuanceEncoding)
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
pub fn CapturedRunIssuancePreparation::finish(
  self : CapturedRunIssuancePreparation,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  guard !self.closed &&
    self.completed is None &&
    self.phase is Done &&
    self.contract is Some(contract) else {
    return Err(CaptureIssuanceEncoding)
  }
  self.contract = None
  self.cancel()
  Ok(contract)
}

///|
/// Transfer the complete capture while retaining only its immutable effect-free
/// computation facts in this same preparation. All borrowed inventories remain
/// read-only until cancel. Cancellation retires aliases, not physical resources.
pub fn CapturedRunIssuancePreparation::finish_retained(
  self : CapturedRunIssuancePreparation,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  guard !self.closed &&
    self.completed is None &&
    self.phase is Done &&
    self.inputs is Some(inputs) &&
    self.contract is Some(contract) else {
    return Err(CaptureIssuanceEncoding)
  }
  // Sixteen existing owner slots plus the descriptor and eleven fields:
  // five contracts, two original inventory references, None-preview and three
  // bounds. Count retained inventory members without copying their arrays.
  let retained_slots = 28L +
    inputs.definitions.length().to_int64() +
    inputs.artifacts.length().to_int64()
  if inputs.preview is Some(_) || retained_slots > self.max_workspace.to_int64() {
    return self.finish()
  }
  self.completed = Some({
    run_definition: inputs.run_definition,
    invocation: inputs.invocation,
    definitions: inputs.definitions,
    artifacts: inputs.artifacts,
    manifest: inputs.manifest,
    receipt: inputs.receipt,
    captured_run: contract,
    dependency_inventory: inputs.dependency_inventory,
    preview: None,
    max_wire_bytes: inputs.max_wire_bytes,
    max_nodes: inputs.max_nodes,
    max_depth: inputs.max_depth,
  })
  // Snapshot/Source/advance/Model/content owners are not part of this fact.
  self.inputs = None
  self.context = None
  self.writer = None
  self.snapshot_inventory = None
  self.source_inventory = None
  self.model_inventory = None
  self.inventory_slots = 0
  self.live = retained_slots.to_int()
  self.peak = Int32::max(self.peak, self.live)
  Ok(contract)
}

///|
fn captured_computation_inventory_matches(
  original : Array[PublicationContract],
  selected : Array[PublicationContract],
) -> Bool {
  if original.length() != selected.length() {
    return false
  }
  for index = 0; index < original.length(); index = index + 1 {
    if !physical_equal(original[index], selected[index]) {
      return false
    }
  }
  true
}

///|
fn CapturedRunIssuancePreparation::matches_computation(
  self : CapturedRunIssuancePreparation,
  selected : ComputationEvidenceInputs,
) -> Bool {
  guard !self.closed &&
    self.phase is Done &&
    self.completed is Some(original) &&
    self.contract is Some(captured) else {
    return false
  }
  original.preview is None &&
  selected.preview is None &&
  physical_equal(original.run_definition, selected.run_definition) &&
  physical_equal(original.invocation, selected.invocation) &&
  physical_equal(original.manifest, selected.manifest) &&
  physical_equal(original.receipt, selected.receipt) &&
  physical_equal(captured, selected.captured_run) &&
  selected.max_wire_bytes >= original.max_wire_bytes &&
  selected.max_nodes >= original.max_nodes &&
  selected.max_depth >= original.max_depth &&
  captured_computation_inventory_matches(
    original.definitions,
    selected.definitions,
  ) &&
  captured_computation_inventory_matches(original.artifacts, selected.artifacts)
}

///|
pub fn CapturedRunIssuancePreparation::cancel(
  self : CapturedRunIssuancePreparation,
) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  match self.phase {
    Root(child) => child.cancel()
    SnapshotInventory(child) | ModelInventory(child) => child.cancel()
    Context(child) => child.cancel()
    Emit(cursor, _) => @json.cancel_emit(cursor)
    Seal(child) => child.cancel()
    Check(child) => child.cancel()
    _ => ()
  }
  if self.writer is Some(writer) {
    @encode.cancel_writer(writer)
  }
  self.inputs = None
  self.completed = None
  self.context = None
  self.writer = None
  self.contract = None
  if self.snapshot_inventory is Some(snapshots) {
    snapshots.clear()
  }
  if self.model_inventory is Some(models) {
    models.clear()
  }
  self.snapshot_inventory = None
  self.source_inventory = None
  self.model_inventory = None
  self.inventory_slots = 0
  self.phase = Done
  self.live = 0
}

///|
/// Read-only fixture synchronization; not a Run outcome or authority proof.
pub fn captured_run_preparation_fixture_phase(
  preparation : CapturedRunIssuancePreparation,
) -> String {
  if preparation.closed {
    return "closed"
  }
  if preparation.completed is Some(_) {
    return "retained"
  }
  match preparation.phase {
    Prepare => "prepare"
    Root(_) => "root-check"
    PrepareChecked => "prepare"
    Advances(_, _) => "source-advances"
    SnapshotInventory(_) => "snapshot-inventory"
    Sources | PrepareContext => "prepare"
    ModelInventory(_) => "model-inventory"
    Context(_) => "context"
    Envelope(_) | Emit(_, _) => "envelope"
    Seal(_) => "seal"
    Check(child) => computation_evidence_check_fixture_phase(child)
    Done => "done"
  }
}

///|
/// Read-only fixture accounting; not custody, authority or completion evidence.
pub fn captured_run_preparation_fixture_inventory(
  preparation : CapturedRunIssuancePreparation,
) -> (Int32, Int32, Bool, Bool) {
  (
    preparation.live,
    preparation.inventory_slots,
    preparation.snapshot_inventory is Some(_),
    preparation.model_inventory is Some(_),
  )
}

///|
fn captured_issuance_work(work : ((Int32) -> Bool)?, amount : Int64) -> Bool {
  if amount < 0L {
    return false
  }
  guard work is Some(spend) else { return true }
  let mut remaining = amount
  while remaining > 0L {
    let chunk = Int64::min(remaining, 2147483647L).to_int()
    if !spend(chunk) {
      return false
    }
    remaining -= chunk.to_int64()
  }
  true
}

///|
// Actual trusted continuation steps consume the original Work BEFORE each
// step. The closed caller returns its view after this synchronous quantum;
// no writer, callback or Work view is retained across an await.
pub fn CapturedRunIssuancePreparation::advance_with_work(
  self : CapturedRunIssuancePreparation,
  quantum : Int32,
  work : (Int32) -> Bool,
) -> Result[(Bool, Int32), CapturedRunIssuanceIssue] {
  if self.closed || self.completed is Some(_) || quantum < 1 {
    return Err(CaptureIssuanceEncoding)
  }
  let mut used = 0
  while used < quantum && !(self.phase is Done) {
    if self.next_step_requires_reference_callback() {
      break
    }
    if !work(1) {
      self.cancel()
      return Err(CaptureIssuanceEncoding)
    }
    match self.step(work=Some(work)) {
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
// The managed Host returns its Work view before these existing live Ref
// callbacks and performs a fresh original-current observation afterward.
pub fn CapturedRunIssuancePreparation::next_step_requires_reference_callback(
  self : CapturedRunIssuancePreparation,
) -> Bool {
  match self.phase {
    Context(child) => child.phase is ContentValue(_, _)
    _ => false
  }
}

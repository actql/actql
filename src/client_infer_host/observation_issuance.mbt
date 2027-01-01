///|
/// Installed bounds for flat publication metadata, not INFER language limits.
/// A whole inventory is emitted one adopted slot per bounded step.
pub(all) struct ObservationIssuanceLimits {
  max_slots : Int32
  max_wire_bytes : Int32
  max_work : Int32
}

///|
// The metadata component shared by the issuer and its Native caller. The
// caller also accounts for any simultaneously held publication resources.
fn observation_issuance_metadata_bytes(
  wire_bytes : Int32,
  slots : Int32,
  owners : Int32,
  generations : Int32,
) -> Int64 {
  wire_bytes.to_int64() * 16L +
  slots.to_int64() * 128L +
  (owners - 1).to_int64() * 256L +
  generations.to_int64() * 256L
}

///|
pub fn original_observation_issuance_slot_count(active : Execution) -> Int32? {
  guard !active.advancing &&
    !active.reclaimed &&
    !active.cancelled &&
    active.phase is Terminal &&
    active.completed is Some(_) &&
    active.model is Some(_) &&
    active.call_scope is Some(_) &&
    active.original_preparation is Some(_) &&
    active.run_binding is Some(_) &&
    active.rows is Some(rows) else {
    return None
  }
  Some(@relation.prepared_infer_rows_count(rows))
}

///|
/// Quote the complete original Model issuer from the actual ordered terminal
/// Calls, including retained Source references and Result input projections.
pub fn original_model_observation_requirements(
  owners : Array[Execution],
  plans : Array[@publication_host.ClientInferPlanGraph],
  generations~ : Array[@publication_host.ClientSerializationGeneration] = [],
  completed_sources~ : Array[@publication.ModelSourceObservation]? = None,
) -> (ObservationIssuanceLimits, Int64)? {
  guard owners.get(0) is Some(first) &&
    first.run_binding is Some(original) &&
    original_model_terminal_generations_match(
      owners,
      original.compiled,
      generations,
    ) &&
    @publication_host.client_compiled_run_infer_originals_match(
      original.compiled,
      plans,
    ) else {
    return None
  }
  if plans.length() != owners.length() {
    return None
  }
  let mut count = 0
  for index, active in owners {
    guard active.run_binding is Some(bound) &&
      physical_equal(bound.compiled, original.compiled) &&
      physical_equal(bound.definition, original.definition) &&
      active.plan is Some(plan) &&
      physical_equal(plan, plans[index]) &&
      active.call_scope is Some(_) &&
      original_observation_issuance_slot_count(active) is Some(slots) &&
      slots <= 2147483645 - count else {
      return None
    }
    count += slots
  }
  let source_inventory = original_observation_sources(owners, completed_sources)
  guard @publication_host.client_compiled_run_infer_observation_policy(
      original.compiled,
    )
    is Some(policy_cid) &&
    original_observation_wire_geometry(
      @publication.run_evidence_value_identity(
        @publication_host.client_compiled_run_template(original.compiled),
      ),
      policy_cid,
      count,
      owners.length(),
      source_inventory,
      generations.length(),
    )
    is Some((max_wire_bytes, _)) else {
    return None
  }
  let limits : ObservationIssuanceLimits = {
    max_slots: count,
    max_wire_bytes,
    max_work: count + 2,
  }
  model_observation_projection_bytes(
    limits.max_wire_bytes,
    count,
    owners.length(),
    source_inventory.references,
    generations.length(),
  ).map(bytes => (limits, bytes))
}

///|
fn original_model_terminal_generations_match(
  owners : Array[Execution],
  compiled : @publication_host.ClientCompiledRun,
  generations : Array[@publication_host.ClientSerializationGeneration],
) -> Bool {
  match generations {
    [] => @publication_host.client_compiled_run_serialization(compiled) is None
    [generation] =>
      @publication_host.client_compiled_run_terminal_model_content(compiled)
      is Some((slot, plan, _)) &&
      owners.get(slot) is Some(active) &&
      active.plan is Some(original) &&
      physical_equal(original, plan) &&
      active.completed is Some(output) &&
      @publication_host.client_serialization_generation_matches_model_output(
        generation, compiled, plan, output,
      )
    _ => false
  }
}

///|
fn model_observation_projection_bytes(
  max_wire_bytes : Int32,
  count : Int32,
  owners : Int32,
  source_references : Int64,
  generations : Int32,
) -> Int64? {
  guard @relation.preparation_array_representation(
      2L,
      count.to_int64() + owners.to_int64(),
      true,
    )
    is Some(arrays) else {
    return None
  }
  // The two arrays borrow existing strings and evidence. The quote also
  // covers the returned pair, its optional carrier and transient scan frame.
  guard @relation.preparation_representation_cost({
      ..arrays,
      record_headers: arrays.record_headers + 3L,
      reference_slots: arrays.reference_slots + 5L,
      scalar_words: arrays.scalar_words + 1L,
    })
    is Some(projection) &&
    observation_issuance_source_storage(
      observation_issuance_metadata_bytes(
        max_wire_bytes, count, owners, generations,
      ),
      source_references,
    )
    is Some(issuer) else {
    return None
  }
  @relation.checked_preparation_add_product(issuer, projection, 1L)
}

///|
// The issuer owns one vector of original Source observations and returns one
// vector of their sealed source-evidence references. Each can hold at most
// one entry per supplied scope reference, including across adjacent Models.
// The retained term includes both array controls, the result wrapper, and
// the single interval tuple/tag alongside writer arguments.
fn observation_issuance_source_storage(
  metadata : Int64,
  references : Int64,
) -> Int64? {
  if references == 0L {
    return Some(metadata)
  }
  guard references <= 2147483647L &&
    @relation.preparation_array_representation(2L, 2L * references, true)
    is Some(arrays) &&
    @relation.preparation_representation_cost({
      ..arrays,
      record_headers: arrays.record_headers + 4L,
      reference_slots: arrays.reference_slots + 7L,
      scalar_words: arrays.scalar_words + 2L,
    })
    is Some(storage) else {
    return None
  }
  @relation.checked_preparation_add_product(metadata, storage, 1L)
}

///|
priv enum ObservationIssuancePhase {
  Begin
  Slot
  Finalize
  Done
}

///|
struct ObservationIssuanceState {
  owners : Array[Execution]
  output_uses : Array[OutputUse]
  captures : Array[@model.VerifiedModelCapture]
  slots : Array[(@model.VerifiedModelCapture, Int32)]
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  template : @publication.RunEvidenceValue
  mut generations : Array[@publication_host.ClientSerializationGeneration]
  artifacts : Array[@publication.RunEvidenceValue]
  policy_cid : String
  sources : Array[@publication.ModelSourceObservation]
  source_interval : (String, String)?
  mut capacity : @model.OriginalModelPublicationCapacity?
  writer : @encode.Writer
  limits : ObservationIssuanceLimits
  max_nodes : Int32
  count : Int32
  mut index : Int32
  mut phase : ObservationIssuancePhase
  mut work : Int32
  mut bindings : Array[@publication.BoundModelSlotCapture]
  mut observation : @publication.RunEvidenceValue?
  mut invocation : @publication.PublicationContract?
}

///|
/// This common owner derives evidence from the real execution and its original
/// admitted Run. Adapters supply neither slot lists nor evidence JSON. Its
/// caller's existing publication ledger reserves metadata custody; this is not
/// a model retry, dispatch grant or another Run state machine.
pub struct ObservationIssuance {
  state : ObservationIssuanceState
  session : @bounded.Session[ObservationIssuanceState, Unit, Issue]
  control : @bounded.Control
  mut token : @bounded.Token
  mut accepted : Bool
  mut reclaimed : Bool
}

///|
fn complete_original_observation_backing_current(
  owners : Array[Execution],
  capacity : @model.OriginalModelPublicationCapacity,
  returning~ : Bool = false,
) -> Bool {
  // Find the actual borrower without reordering the compiler inventory.
  let found = owners.any(active => {
    active.model is Some(model) &&
    active.call_scope is Some(scope) &&
    @model.original_model_publication_capacity_current(
      capacity,
      model,
      scope,
      returning~,
    )
  })
  found &&
  owners.all(active => {
    !active.advancing &&
    !active.reclaimed &&
    active.phase is Terminal &&
    active.model is Some(model) &&
    active.call_scope is Some(scope) &&
    @model.original_model_publication_capacity_matches_parent(
      capacity,
      model,
      scope,
      returning~,
    )
  })
}

///|
// New issuance still needs the original handed-off read. Retirement of
// already-owned metadata needs its SAME live Model/publication backing, not
// permission to produce more evidence after the read consumer was stopped.
fn complete_original_observation_funding_current(
  owners : Array[Execution],
  capacity : @model.OriginalModelPublicationCapacity,
) -> Bool {
  !owners.is_empty() &&
  owners.all(original_infer_publication_owner_current) &&
  complete_original_observation_backing_current(owners, capacity)
}

///|
fn observation_issuance_backing_current(
  state : ObservationIssuanceState,
  returning~ : Bool = false,
) -> Bool {
  state.capacity is Some(capacity) &&
  complete_original_observation_backing_current(
    state.owners,
    capacity,
    returning~,
  )
}

///|
fn observation_issuance_funding_current(
  state : ObservationIssuanceState,
) -> Bool {
  state.capacity is Some(capacity) &&
  complete_original_observation_funding_current(state.owners, capacity)
}

///|
fn charge_observation_issuance_step(
  state : ObservationIssuanceState,
) -> Result[Unit, Issue] {
  guard state.capacity is Some(capacity) &&
    complete_original_observation_funding_current(state.owners, capacity) else {
    return Err(Model(@model.OutputIdentity))
  }
  @model.charge_original_model_observation_step(capacity).map_err(issue => {
    Model(issue)
  })
}

///|
fn original_observation_source_matches(
  left : @publication.ModelSourceObservation,
  right : @publication.ModelSourceObservation,
) -> Bool {
  @publication.run_evidence_value_identity(left.source) ==
    @publication.run_evidence_value_identity(right.source) &&
  @publication.run_evidence_value_identity(left.input) ==
    @publication.run_evidence_value_identity(right.input) &&
  left.started_at == right.started_at &&
  left.completed_at == right.completed_at
}

///|
/// All compiler-retained original Model occurrences share ONE existing
/// publication borrow on their SAME parent Ledger. Original execution/Scope,
/// ordered Plan membership and complete Run inventory remain mandatory.
/// This neither creates a Ledger nor treats completed output as a grant.
pub fn start_complete_original_observation_issuance(
  owners : Array[Execution],
  capacity : @model.OriginalModelPublicationCapacity,
  limits : ObservationIssuanceLimits,
  generations~ : Array[@publication_host.ClientSerializationGeneration] = [],
  completed_sources~ : Array[@publication.ModelSourceObservation]? = None,
) -> Result[ObservationIssuance, Issue] {
  if !complete_original_observation_funding_current(owners, capacity) {
    return Err(Model(@model.OutputIdentity))
  }
  if limits.max_slots < 0 || limits.max_wire_bytes < 1 || limits.max_work < 1 {
    return Err(InvalidAdvance)
  }
  guard owners.get(0) is Some(first) && first.run_binding is Some(bound) else {
    return Err(Model(@model.OutputIdentity))
  }
  let plans = @publication_host.client_compiled_run_infers(bound.compiled)
  if plans.length() != owners.length() {
    return Err(Model(@model.OutputIdentity))
  }
  // This compiler currently retains at most one Content component. Require
  // its actual completion or authenticated recovered token attached to the
  // original Model owner, not a caller's claim that generation succeeded.
  let content_count = if @publication_host.client_compiled_run_serialization(
      bound.compiled,
    )
    is Some(_) {
    1
  } else {
    0
  }
  if generations.length() != content_count {
    return Err(Model(@model.OutputIdentity))
  }
  for generation in generations {
    if @publication_host.client_serialization_generation_capture_for(
        generation,
        bound.compiled,
        bound.definition,
      )
      is None ||
      (
        !original_model_terminal_generations_match(
          owners,
          bound.compiled,
          generations,
        ) &&
        !owners.any(active => {
          if active.serialized_generation is Some(original) &&
            physical_equal(original, generation) {
            return true
          }
          @publication_host.client_serialization_generation_output_for(
            generation,
            bound.compiled,
          )
          is Some(output) &&
          active.serialized_output is Some(original) &&
          @relation.completed_output_same_occurrence(output, original)
        })
      ) {
      return Err(Model(@model.OutputIdentity))
    }
  }
  let mut count = 0
  for index in 0..<owners.length() {
    let active = owners[index]
    guard active.run_binding is Some(current) &&
      physical_equal(current.compiled, bound.compiled) &&
      @publication.publication_contract_identity(current.definition) ==
      @publication.publication_contract_identity(bound.definition) &&
      active.plan is Some(plan) &&
      physical_equal(plan, plans[index]) &&
      active.call_scope is Some(_) &&
      active.rows is Some(rows) &&
      active.model is Some(model) &&
      !active.reclaimed &&
      !active.cancelled &&
      active.phase is Terminal &&
      active.completed is Some(_) &&
      @model.model_execution_has_adopted_evidence(model) else {
      return Err(Model(@model.OutputIdentity))
    }
    // All prepared rows are slots, including masked/failed outcomes. Counting
    // these owned rows creates no capture/output borrow or additional array.
    let calls = @relation.prepared_infer_rows_count(rows)
    if calls > limits.max_slots - count {
      return Err(Model(@model.ItemLimit))
    }
    count += calls
  }
  if completed_sources is Some(originals) &&
    !observation_source_candidates(owners, None).all(source => {
      originals.iter().any(original => original_observation_source_matches(original, source))
    }) {
    return Err(Model(@model.OutputIdentity))
  }
  let source_inventory = original_observation_sources(owners, completed_sources)
  guard @publication_host.client_compiled_run_infer_observation_policy(
      bound.compiled,
    )
    is Some(policy_cid) else {
    return Err(Model(@model.OutputIdentity))
  }
  let template = @publication_host.client_compiled_run_template(bound.compiled)
  guard original_observation_wire_geometry(
      @publication.run_evidence_value_identity(template),
      policy_cid,
      count,
      owners.length(),
      source_inventory,
      generations.length(),
    )
    is Some((_, max_nodes)) else {
    return Err(InvalidAdvance)
  }
  guard observation_issuance_source_storage(
      observation_issuance_metadata_bytes(
        limits.max_wire_bytes,
        count,
        owners.length(),
        generations.length(),
      ),
      source_inventory.references,
    )
    is Some(workspace) else {
    return Err(Model(@model.InvalidLimits))
  }
  if !complete_original_observation_funding_current(owners, capacity) {
    return Err(Model(@model.OutputIdentity))
  }
  // The issuer quote is metadata payload. The carrier's added reference
  // remains live alongside it and cannot become spare metadata capacity.
  guard @model.original_model_publication_payload_extent(workspace)
    is Some(retained) &&
    @model.original_model_publication_payload_extent(0L) is Some(execution) else {
    return Err(Model(@model.InvalidLimits))
  }
  if !@model.original_model_publication_capacity_covers(
      capacity, retained, execution,
    ) {
    return Err(Model(@model.Ledger(@resources.RetentionLimit)))
  }
  let captures : Array[@model.VerifiedModelCapture] = []
  let output_uses : Array[OutputUse] = []
  let release = () => {
    for capture in captures {
      @model.release_verified_model_capture(capture) |> ignore
    }
    for output in output_uses {
      release_output(output) |> ignore
    }
  }
  for active in owners {
    guard acquire_capture(active) is Some(capture) else {
      release()
      return Err(Model(@model.OutputIdentity))
    }
    captures.push(capture)
    let calls = @model.verified_model_capture_call_count(capture).unwrap()
    if calls != @relation.prepared_infer_rows_count(active.rows.unwrap()) {
      release()
      return Err(Model(@model.OutputIdentity))
    }
    guard acquire_output(active) is Some(output) else {
      release()
      return Err(Model(@model.OutputIdentity))
    }
    output_uses.push(output)
  }
  let writer = @encode.writer(
    limits.max_wire_bytes,
    max_nodes,
    OBSERVATION_WIRE_DEPTH,
  ) catch {
    _ => {
      release()
      return Err(InvalidAdvance)
    }
  }
  let artifacts : Array[@publication.RunEvidenceValue] = []
  let sources : Array[@publication.ModelSourceObservation] = Array(
    capacity=source_inventory.references.to_int(),
  )
  let slots : Array[(@model.VerifiedModelCapture, Int32)] = []
  for source in observation_source_candidates(owners, completed_sources) {
    let cid = @publication.run_evidence_value_identity(source.source)
    let mut seen = false
    for candidate in sources {
      if @publication.run_evidence_value_identity(candidate.source) != cid {
        continue
      }
      if completed_sources is Some(_) ||
        !original_observation_source_matches(candidate, source) {
        @encode.cancel_writer(writer)
        release()
        return Err(Model(@model.OutputIdentity))
      }
      seen = true
      break
    }
    if !seen {
      sources.push(source)
    }
  }
  for index in 0..<owners.length() {
    let scope = owners[index].call_scope.unwrap()
    artifacts.push(@publication_host.client_infer_call_scope_artifact(scope))
    let capture = captures[index]
    for slot in 0..<@model.verified_model_capture_call_count(capture).unwrap() {
      slots.push((capture, slot))
    }
  }
  let state : ObservationIssuanceState = {
    owners: owners.copy(),
    output_uses,
    captures,
    slots,
    compiled: bound.compiled,
    definition: bound.definition,
    template,
    generations: generations.copy(),
    artifacts,
    sources,
    source_interval: source_inventory.interval,
    policy_cid,
    capacity: Some(capacity),
    writer,
    limits,
    max_nodes,
    count,
    index: 0,
    phase: Begin,
    work: 0,
    bindings: [],
    observation: None,
    invocation: None,
  }
  let control = @bounded.control()
  let (session, token) = @bounded.start(
    control,
    state,
    advance_observation_issuance_step,
    _ => true,
    _ => true,
  )
  Ok({ state, session, control, token, accepted: false, reclaimed: false, })
}

///|
fn observation_content_captures(
  state : ObservationIssuanceState,
) -> Array[@publication.BoundContentGeneration]? {
  let captures = Array(capacity=state.generations.length())
  for generation in state.generations {
    guard @publication_host.client_serialization_generation_capture_for(
        generation,
        state.compiled,
        state.definition,
      )
      is Some(capture) else {
      return None
    }
    captures.push(capture)
  }
  Some(captures)
}

///|
fn emit_observation_issuance_step(
  state : ObservationIssuanceState,
) -> Result[Unit, Issue] raise @encode.EncodeFailure {
  let writer = state.writer
  // Physical byte custody remains with the existing Content/Store owner.
  // Recheck its live fence at every bounded step and at publication adoption;
  // a previously observed CID is not a permanent availability grant.
  guard observation_content_captures(state) is Some(generations) else {
    return Err(Model(@model.OutputIdentity))
  }
  match state.phase {
    Begin => {
      guard emit_observation_prefix(
        writer,
        @publication.run_evidence_value_identity(state.template),
        state.policy_cid,
        Original(state.artifacts),
        Original(state.sources),
        state.source_interval,
        Original(generations),
      ) else {
        return Err(Model(@model.OutputIdentity))
      }
      @encode.begin_array(writer)
      state.phase = if state.count == 0 { Finalize } else { Slot }
    }
    Slot => {
      let (capture, slot) = state.slots[state.index]
      let record = match
        @model.verified_model_capture_owned_slot(capture, slot) {
        Ok(value) => value
        Err(issue) => return Err(Model(issue))
      }
      let binding = match
        @model.bind_verified_model_slot_capture(capture, slot, record) {
        Ok(value) => value
        Err(issue) => return Err(Model(issue))
      }
      @encode.string_value(
        writer,
        @publication.run_evidence_value_identity(record),
      )
      state.bindings.push(binding)
      state.index += 1
      if state.index == state.count {
        state.phase = Finalize
      }
    }
    Finalize => {
      @encode.end_array(writer)
      @encode.end_object(writer)
      let observation = match
        @publication.seal_run_evidence_value(
          "observation_set",
          @encode.finish(writer),
          state.limits.max_wire_bytes,
          state.max_nodes,
          OBSERVATION_WIRE_DEPTH,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Model(@model.InvocationEvidence(issue)))
      }
      let content = if generations.is_empty() {
        @publication.NoContentGenerations
      } else {
        @publication.OriginalContentGenerations(generations)
      }
      let issued = @publication.issue_run_invocation_from_originals(
        state.template,
        observation,
        @publication.OriginalModelSlots(state.bindings),
        content,
        state.limits.max_wire_bytes,
        state.max_nodes,
        OBSERVATION_WIRE_DEPTH,
      )
      let invocation = match issued {
        Ok(value) => value
        Err(issue) => return Err(Model(@model.InvocationEvidence(issue)))
      }
      state.observation = Some(observation)
      state.invocation = Some(invocation)
      state.phase = Done
    }
    Done => ()
  }
  Ok(())
}

///|
fn advance_observation_issuance_step(
  state : ObservationIssuanceState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[Unit, Issue] {
  if @bounded.stop_requested(reader) is Some(reason) {
    return @bounded.Stopped(reason, 0, 0)
  }
  if quantum < 1 {
    return @bounded.Failed(InvalidAdvance, 0, 0)
  }
  if state.work >= state.limits.max_work {
    return @bounded.Failed(Model(@model.WorkLimit), 0, 0)
  }
  if charge_observation_issuance_step(state) is Err(issue) {
    return @bounded.Failed(issue, 0, 0)
  }
  state.work += 1
  match
    (emit_observation_issuance_step(state) catch {
      _ => Err(Model(@model.OutputValue))
    }) {
    Err(issue) => @bounded.Failed(issue, 1, 1)
    Ok(_) =>
      if state.phase is Done {
        @bounded.Complete((), 1, 1)
      } else {
        @bounded.Continue(1, 1)
      }
  }
}

///|
pub fn advance_observation_issuance(
  active : ObservationIssuance,
  quantum : Int32,
) -> Result[(Bool, Int64), Issue] {
  match @bounded.advance(active.session, active.token, quantum) {
    Err(_) => Err(InvalidAdvance)
    Ok(@bounded.ContinueWith(token, work~, ..)) => {
      active.token = token
      Ok((false, work))
    }
    Ok(@bounded.Completed(_, work~, ..)) => {
      active.accepted = true
      Ok((true, work))
    }
    Ok(@bounded.FailedWith(issue, ..)) => Err(issue)
    Ok(@bounded.StoppedWith(_, ..)) => Err(Model(@model.Cancelled))
  }
}

///|
pub fn observation_issuance_value(
  active : ObservationIssuance,
) -> (@publication.RunEvidenceValue, @publication.PublicationContract)? {
  if active.accepted &&
    !active.reclaimed &&
    observation_issuance_funding_current(active.state) &&
    active.state.generations.all(generation => {
      @publication_host.client_serialization_generation_capture_for(
        generation,
        active.state.compiled,
        active.state.definition,
      )
      is Some(_)
    }) &&
    // Generation availability may cross a physical callback. Recheck the same
    // original funding immediately before exposing the sealed values.
    observation_issuance_funding_current(active.state) {
    Some((active.state.observation.unwrap(), active.state.invocation.unwrap()))
  } else {
    None
  }
}

///|
/// Borrow the sealed observation and all its live Content proofs together for
/// the existing publication receipt.
pub fn observation_issuance_value_with_content(
  active : ObservationIssuance,
) -> (
  @publication.RunEvidenceValue,
  @publication.PublicationContract,
  Array[@publication.BoundContentGeneration],
)? {
  let state = active.state
  guard active.accepted &&
    !active.reclaimed &&
    observation_issuance_funding_current(state) &&
    observation_content_captures(state) is Some(captures) &&
    // Content availability can call the Store. Fence retirement at return.
    !active.reclaimed &&
    observation_issuance_funding_current(state) else {
    return None
  }
  Some((state.observation.unwrap(), state.invocation.unwrap(), captures))
}

///|
/// Immutable classification of the original already verified slot binding.
/// Callers first borrow the completed observation at its current boundary;
/// inspecting each slot adds no callback, capture issuance or output use.
pub fn observation_issuance_slot_outcome(
  active : ObservationIssuance,
  index : Int32,
) -> String? {
  if !active.accepted ||
    active.reclaimed ||
    index < 0 ||
    active.state.bindings.length() != active.state.count {
    return None
  }
  active.state.bindings
  .get(index)
  .bind(binding => @publication.bound_model_slot_capture_outcome(binding))
}

///|
/// Locate an original Work in the complete issuer at the Preview boundary.
/// The returned offset selects its existing slots without reobserving them.
pub fn observation_issuance_owner_slot_offset(
  active : ObservationIssuance,
  selected : Execution,
) -> Int32? {
  guard active.accepted && !active.reclaimed else { return None }
  let mut offset = 0
  for owner in active.state.owners {
    if physical_equal(owner, selected) {
      return Some(offset)
    }
    guard original_observation_issuance_slot_count(owner) is Some(count) &&
      count <= active.state.count - offset else {
      return None
    }
    offset += count
  }
  None
}

///|
/// Original Source evidence inventory already selected by this flat issuer.
/// Pure projection after the completed-value borrow; no per-Source callback,
/// independent deduplication or fresh Source observation is performed.
pub fn observation_issuance_source_originals(
  active : ObservationIssuance,
) -> Array[@publication.RunEvidenceValue]? {
  if !active.accepted || active.reclaimed {
    return None
  }
  Some(active.state.sources.map(source => source.source))
}

///|
/// The same interval the completed issuer encoded with these Source receipts.
pub fn observation_issuance_source_interval(
  active : ObservationIssuance,
) -> (String, String)? {
  if !active.accepted || active.reclaimed {
    return None
  }
  active.state.source_interval
}

///|
/// Result derivation borrows exactly the input IDs and invocation evidence
/// associated with this completed issuer. The caller has already reserved
/// the two output arrays on the same original publication capacity.
pub fn original_model_publication_inputs(
  active : ObservationIssuance,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> (Array[String], Array[@publication.RunEvidenceValue])? {
  let state = active.state
  guard state.capacity is Some(capacity) &&
    physical_equal(state.compiled, compiled) &&
    physical_equal(state.definition, definition) &&
    original_model_terminal_generations_match(
      state.owners,
      compiled,
      state.generations,
    ) &&
    observation_issuance_value(active) is Some(_) &&
    state.bindings.length() == state.count &&
    model_observation_projection_bytes(
      state.limits.max_wire_bytes,
      state.count,
      state.owners.length(),
      state.sources.length().to_int64(),
      state.generations.length(),
    )
    is Some(bytes) &&
    @model.original_model_publication_payload_extent(bytes) is Some(extent) &&
    @model.original_model_publication_capacity_covers(capacity, extent, extent) else {
    return None
  }
  let inputs = Array(capacity=state.artifacts.length())
  for artifact in state.artifacts {
    inputs.push(@publication.run_evidence_value_identity(artifact))
  }
  let evidence = Array(capacity=state.count)
  let mut absolute = 0
  for owner in state.owners {
    guard original_observation_issuance_slot_count(owner) is Some(count) else {
      return None
    }
    for slot in 0..<count {
      guard observation_issuance_slot_outcome(active, absolute) is Some(outcome) else {
        return None
      }
      if outcome == "ok" {
        guard invocation_evidence(owner, slot) is Some(original) else {
          return None
        }
        evidence.push(original)
      }
      absolute += 1
    }
  }
  if absolute != state.count || observation_issuance_value(active) is None {
    return None
  }
  Some((inputs, evidence))
}

///|
pub fn cancel_observation_issuance(active : ObservationIssuance) -> Bool {
  if active.reclaimed || @bounded.session_stopped(active.session) {
    false
  } else {
    @bounded.request_cancel(active.control)
  }
}

///|
pub fn cleanup_observation_issuance(
  active : ObservationIssuance,
) -> Result[Bool, Issue] {
  if active.reclaimed {
    return Ok(true)
  }
  if !@bounded.session_stopped(active.session) {
    return Ok(false)
  }
  if !observation_issuance_backing_current(active.state, returning=true) {
    return Err(Model(@model.OutputIdentity))
  }
  // Check each Model's current fence before retiring its capture use.
  if !active.state.captures.all(capture => {
      @model.verified_model_capture_call_count(capture) is Some(_)
    }) ||
    !active.state.owners.all(owner => {
      owner.model is Some(model) &&
      @model.model_execution_mutation_current(model) is Ok(_)
    }) {
    return Err(Model(@model.OutputIdentity))
  }
  match @bounded.cleanup(active.session) {
    Err(_) => return Err(InvalidAdvance)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  @encode.cancel_writer(active.state.writer)
  active.state.bindings = []
  active.state.observation = None
  active.state.invocation = None
  for capture in active.state.captures {
    @model.release_verified_model_capture(capture) |> ignore
  }
  for output in active.state.output_uses {
    release_output(output) |> ignore
  }
  // These arrays are private to this issuer (owners/generations were copied).
  // Retire their backing references, not escaped immutable contract values.
  active.state.captures.clear()
  active.state.captures.shrink_to_fit()
  active.state.output_uses.clear()
  active.state.output_uses.shrink_to_fit()
  active.state.slots.clear()
  active.state.slots.shrink_to_fit()
  active.state.owners.clear()
  active.state.owners.shrink_to_fit()
  active.state.artifacts.clear()
  active.state.artifacts.shrink_to_fit()
  active.state.sources.clear()
  active.state.sources.shrink_to_fit()
  active.state.generations = []
  // The caller still owns post-issuer Store bodies and aliases. It returns
  // the publication borrow after those children retire, before Model cleanup.
  active.state.capacity = None
  active.reclaimed = true
  Ok(true)
}

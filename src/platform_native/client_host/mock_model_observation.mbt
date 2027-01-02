///|
fn terminal_model_source_receipt_requirements(
  graph : @strategy_view.CheckedDAG,
) -> @set.Set[@strategy_view.SourceOccurrenceAddress] {
  let required = @set.Set([])
  for address in graph.source_occurrence_addresses() {
    required.insert(address)
  }
  required
}

///|
/// Direct receipts use installed slots. Keyed receipts use the checked Source
/// address. Both come from the terminal Run, even when no Model read them.
fn complete_native_model_observation_sources(
  graph : @strategy_view.CheckedDAG,
  count : Int32,
  scope : String,
  started : String,
  completed : String,
  direct_at : (Int32) -> @host.ClientInferSourceReceipt?,
  lookup_at : (@strategy_view.SourceOccurrenceAddress) -> (
    @host.ClientKeyedLookupObservation,
    String,
  )?,
) -> Result[
  Array[@publication.ModelSourceObservation],
  NativeClientSourceWorkIssue,
] {
  let sources : Array[@publication.ModelSourceObservation] = Array(
    capacity=count,
  )
  let mut direct_count = count
  for address in graph.source_occurrence_addresses() {
    if address is @strategy_view.LookupInput(..) {
      direct_count -= 1
    }
  }
  // The bound Direct index can differ from authored order after a split.
  for slot in 0..<direct_count {
    guard graph.direct_source_decision(slot) is Ok(original) &&
      original.occurrence_address() is @strategy_view.DirectInput(..) &&
      direct_at(slot) is Some(receipt) &&
      @host.admit_client_run_source_receipt_observation(
        receipt, scope, started, completed,
      )
      is Ok(observed) else {
      return Err(FileWorkSourceBinding)
    }
    sources.push(observed)
  }
  for address in graph.source_occurrence_addresses() {
    guard address is @strategy_view.LookupInput(..) else { continue }
    guard lookup_at(address) is Some((observed, observed_at)) &&
      @host.admit_client_keyed_source_observation(
        observed, scope, started, observed_at,
      )
      is Ok(original) else {
      return Err(FileWorkSourceBinding)
    }
    sources.push(original)
  }
  if sources.length() == count {
    Ok(sources)
  } else {
    Err(FileWorkSourceBinding)
  }
}

///|
fn borrow_completed_native_model_lookup(
  lookup : @host.ClientKeyedLookupInput,
  scope : String,
) -> (@host.ClientKeyedLookupObservation, String)? {
  guard @host.client_keyed_lookup_native_completion(lookup) is Some(completion) &&
    @publication.model_lookup_receipt_interval(completion.receipt)
    is Some((_, observed_at)) &&
    @host.issue_client_keyed_lookup_observation(lookup, scope, observed_at)
    is Ok(observed) else {
    return None
  }
  Some((observed, observed_at))
}

///|
/// Form one publication issuer on the first completed configured Work. The
/// original Request has already funded the temporary vector of executions.
pub fn NativeClientMockModelWork::prepare_model_run_observation(
  self : Self,
  works : Array[NativeClientMockModelWork],
  plans : Array[@host.ClientInferPlanGraph],
  effect_group~ : Bool = false,
  generations~ : Array[@host.ClientSerializationGeneration] = [],
  completed_sources~ : Array[@publication.ModelSourceObservation],
) -> Result[Unit, NativeClientMockModelIssue] {
  self.prepare_owned_model_run_observation(
    works,
    plans,
    effect_group~,
    effect_store=None,
    generations~,
    completed_sources~,
  )
}

///|
fn NativeClientMockModelWork::prepare_owned_model_run_observation(
  self : Self,
  works : Array[NativeClientMockModelWork],
  plans : Array[@host.ClientInferPlanGraph],
  effect_group~ : Bool,
  effect_store~ : @publication_store.Store?,
  generations~ : Array[@host.ClientSerializationGeneration] = [],
  completed_sources~ : Array[@publication.ModelSourceObservation],
) -> Result[Unit, NativeClientMockModelIssue] {
  let original_store = (work : NativeClientMockModelWork) => {
    match work.provider_role {
      Mock(_) if work.scheduled_mock_store is None => effect_store
      _ => work.original_model_store()
    }
  }
  let selected = if effect_group { works.last() } else { works.get(0) }
  guard !self.advancing &&
    self.observation_extent is None &&
    self.observation is None &&
    selected is Some(issuer) &&
    physical_equal(issuer, self) &&
    plans.length() == works.length() &&
    original_store(self) is Some(store) &&
    (match effect_store {
      Some(expected) => physical_equal(expected, store)
      None => true
    }) &&
    self.active is Some(active) else {
    return Err(ForeignOriginal)
  }
  let owners = Array(capacity=works.length())
  for index, work in works {
    guard !work.closing &&
      !work.closed &&
      !work.advancing &&
      work.settlement is None &&
      work.active is Some(original) &&
      original_store(work) is Some(work_store) &&
      physical_equal(work_store, store) &&
      physical_equal(work.capture, self.capture) &&
      physical_equal(work.request, self.request) &&
      physical_equal(work.compiled, self.compiled) &&
      physical_equal(work.definition, self.definition) &&
      physical_equal(work.graph, plans[index]) &&
      (
        work.publication_capacity is None ||
        (
          effect_group &&
          work.local_scan is Some(_) &&
          work.local_receipt is Some(_)
        )
      ) &&
      work.observation is None else {
      return Err(ForeignOriginal)
    }
    owners.push(original)
  }
  guard @infer.original_model_observation_requirements(
      owners,
      plans,
      generations~,
      completed_sources~,
    )
    is Some((limits, bytes)) &&
    @execution.execution_capacity(bytes, bytes) is Some(issuer) &&
    @execution.add_execution_capacity(
      self._retained_observation_capacity,
      issuer,
    )
    is Some(payload) else {
    return Err(Encoding)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let capacity = match self.publication_capacity {
    Some(capacity) => {
      // The completed Unit receipt and its backed body are still borrowed.
      // Add the issuer to that live extent on the Work's original token.
      guard @execution.execution_capacity(
          self.publication_retained,
          self.publication_execution,
        )
        is Some(held) &&
        @execution.add_execution_capacity(held, payload) is Some(required) else {
        return Err(Encoding)
      }
      match self.grow_observation_capacity(required) {
        Err(issue) => return Err(issue)
        Ok(_) => capacity
      }
    }
    None => {
      let capacity = match
        @infer.reserve_original_infer_publication_capacity(
          active,
          @execution.execution_capacity_retained_bytes(payload),
          @execution.execution_capacity_execution_bytes(payload),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Model(issue))
      }
      // Retain the token if the constructor refuses after the reservation.
      self.publication_capacity = Some(capacity)
      self.publication_retained = @model.original_model_publication_retained_bytes(
        capacity,
      )
      self.publication_execution = @model.original_model_publication_execution_bytes(
        capacity,
      )
      capacity
    }
  }
  self.observation_extent = @execution.execution_capacity(
    self.publication_retained,
    self.publication_execution,
  ).map(extent => {
    if effect_group {
      EffectObservationExtent(extent)
    } else {
      ResultObservationExtent(extent)
    }
  })
  @infer.start_complete_original_observation_issuance(
    owners,
    capacity,
    limits,
    generations~,
    completed_sources~,
  )
  .map_err(issue => NativeClientMockModelIssue::Model(issue))
  .map(issued => self.observation = Some(issued))
}

///|
/// Issue the original observations for the completed Model Work.
pub fn NativeClientMockModelWork::finish_model_run_observation(
  self : Self,
  works : Array[NativeClientMockModelWork],
  plans : Array[@host.ClientInferPlanGraph],
  generations~ : Array[@host.ClientSerializationGeneration] = [],
  completed_sources~ : Array[@publication.ModelSourceObservation],
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    mock_model_require(
      self.prepare_model_run_observation(
        works,
        plans,
        generations~,
        completed_sources~,
      ),
    )
    while !mock_model_require(self.advance_observation()) {

    }
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
/// Advance only the original flat evidence issuer, never the Model/provider.
pub fn NativeClientMockModelWork::advance_observation(
  self : Self,
) -> Result[Bool, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.observation is Some(issued) &&
    self.publication_capacity is Some(_) else {
    return Err(NotOpened)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  @infer.advance_observation_issuance(issued, 1)
  .map(value => value.0)
  .map_err(issue => NativeClientMockModelIssue::Model(issue))
}

///|
/// Borrow the already issued original contracts. Their identity is evidence,
/// not a Preview, publication permission, durable save or physical cleanup ACK.
pub fn NativeClientMockModelWork::observation_original(
  self : Self,
) -> (@publication.RunEvidenceValue, @publication.PublicationContract)? {
  self.retained_observation_issuer().bind(@infer.observation_issuance_value)
}

///|
fn NativeClientMockModelWork::retained_observation_issuer(
  self : Self,
) -> @infer.ObservationIssuance? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.publication_capacity is Some(_) else {
    return None
  }
  self.observation
}

///|
fn NativeClientMockModelWork::completed_observation_rows_fit(
  self : Self,
  count : Int32,
) -> Bool {
  let output_rows = self._retained_limits.output_rows
  output_rows >= 0 && count <= output_rows
}

///|
/// Borrow the original completed Model observations at the Preview boundary.
/// The same issuer performs its current check once for this projection; no
/// capture is replayed, response rehashed or Model/Run issued. The caller's
/// retained capture operation backs the bounded array before entry.
pub fn NativeClientMockModelWork::completed_observation_originals(
  self : Self,
) -> (
  @publication.RunEvidenceValue,
  @publication.PublicationContract,
  Array[@publication.RunEvidenceValue],
  Array[@publication.RunEvidenceValue],
)? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.active is Some(active) &&
    self.prepared is Some(prepared) &&
    self.observation is Some(issued) &&
    @model.prepared_model_call_count(prepared) is Some(count) &&
    self.completed_observation_rows_fit(count) else {
    return None
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  guard @infer.observation_issuance_value(issued)
    is Some((observation, invocation)) &&
    @infer.observation_issuance_owner_slot_offset(issued, active)
    is Some(offset) else {
    return None
  }
  let originals = []
  for slot in 0..<count {
    guard @infer.observation_issuance_slot_outcome(issued, offset + slot)
      is Some(outcome) else {
      return None
    }
    // A response-less failure remains in the original flat observation; it
    // has no successful invocation/response Artifact to add to Preview.
    if outcome == "ok" {
      guard @infer.invocation_evidence(active, slot) is Some(original) else {
        return None
      }
      originals.push(original)
    }
  }
  if self.closing ||
    self.closed ||
    !self.active.map(value => physical_equal(value, active)).unwrap_or(false) ||
    !self.observation
    .map(value => physical_equal(value, issued))
    .unwrap_or(false) {
    return None
  }
  guard @infer.observation_issuance_source_originals(issued) is Some(sources) else {
    return None
  }
  Some((observation, invocation, originals, sources))
}

///|
fn NativeClientMockModelWork::close_observation(
  self : Self,
) -> Result[Bool, NativeClientMockModelIssue] {
  // The command severs its semantic body alias first. Retire this original
  // projection's export/uses before the complete issuer and its same-parent
  // reservation. Cancellation is not Model/Store/physical cleanup evidence.
  self.local_observation = None
  self.publication_inputs = None
  if self.local_scan is Some(scan) {
    @execution.cancel_completed_relation_identity_scan(scan) |> ignore
    self.local_scan = None
  }
  if self.local_receipt is Some(receipt) {
    @execution.cancel_completed_relation_export_receipt(receipt)
    self.local_receipt = None
  }
  if self.local_use is Some(held) {
    @infer.release_output(held) |> ignore
    self.local_use = None
  }
  if self.observation is Some(issued) {
    @infer.cancel_observation_issuance(issued) |> ignore
    // Process cancellation on this SAME bounded issuer; no Model work or
    // publication can restart. Keep it retained on a pending cleanup result.
    @infer.advance_observation_issuance(issued, 1) |> ignore
    match @infer.cleanup_observation_issuance(issued) {
      Err(issue) => return Err(Model(issue))
      Ok(false) => return Ok(false)
      Ok(true) => self.observation = None
    }
  }
  if self.publication_capacity is Some(capacity) {
    match @infer.release_original_infer_publication_capacity(capacity) {
      Err(issue) => return Err(Model(issue))
      Ok(false) => return Ok(false)
      Ok(true) => {
        self.publication_capacity = None
        self.observation_extent = None
        self.publication_retained = 0L
        self.publication_execution = 0L
      }
    }
  }
  Ok(true)
}

///|
/// The original issuer remains held. Add the actual metadata start inventory
/// before constructing it; keep the output use before any fallible conversion.
pub fn NativeClientMockModelWork::prepare_local_observation(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.publication_capacity is Some(_) &&
    self.active is Some(active) &&
    self.observation is Some(issued) &&
    self.local_use is None &&
    (
      (self.local_scan is None && self.local_receipt is None) ||
      (self.local_scan is Some(_) && self.local_receipt is Some(_))
    ) &&
    self.local_observation is None else {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  guard @infer.observation_issuance_value(issued) is Some(_) &&
    @infer.acquire_output(active) is Some(held) else {
    return Err(ForeignOriginal)
  }
  self.local_use = Some(held)
  if self.local_receipt is Some(_) {
    return Ok(())
  }
  guard @infer.borrow_original_model_observation_relations(
      held,
      self.compiled,
      self.definition,
      self.graph,
    )
    is Some((_, outcomes)) else {
    return Err(ForeignOriginal)
  }
  let limits = self._retained_limits
  guard self.observation_issuer_capacity() is Some(base) &&
    @execution.completed_relation_identity_scan_start_construction_capacity(
      outcomes,
      retain_body=true,
    )
    is Some(start) &&
    @execution.add_execution_capacity(base, start) is Some(required) else {
    return Err(Encoding)
  }
  match self.grow_observation_capacity(required) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let scan = match
    @execution.start_completed_relation_identity_scan(
      outcomes,
      limits.output_rows,
      limits.output_values,
      limits.identity.wire,
      limits.identity.logical_wire,
      limits.identity.schema,
      limits.identity.work,
      limits.identity.workspace,
      incremental_metadata=true,
      retain_body=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Model(@infer.IdentityExport(issue)))
  }
  self.local_scan = Some(scan)
  Ok(())
}

///|
/// Advance the original raw-outcome export only. The input CID/schema come
/// from the same CallScope's first completed export, without another scan.
pub fn NativeClientMockModelWork::advance_local_observation(
  self : Self,
) -> Result[Bool, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.local_use is Some(held) &&
    self.local_scan is Some(scan) &&
    self.observation is Some(issued) &&
    self.local_observation is None else {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let receipt = match self.local_receipt {
    Some(receipt) => receipt
    None =>
      match self.advance_local_observation_scan(scan) {
        Err(issue) => return Err(issue)
        Ok(None) => return Ok(false)
        Ok(Some(receipt)) => receipt
      }
  }
  // The projection already starts with this token's complete held peak,
  // including the body scan/join backing. Add only its actual new writers;
  // independently adding the body again would duplicate retained demand.
  guard self.local_observation_projection_capacity(receipt) is Some(projecting) &&
    @execution.completed_relation_identity_scan_body(scan, receipt) is Some(_) else {
    return Err(Encoding)
  }
  match self.grow_observation_capacity(projecting) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard @infer.issue_original_local_model_observation_from_scope(
      held, issued, receipt,
    )
    is Some(observation) else {
    return Err(ForeignOriginal)
  }
  self.local_observation = Some(observation)
  Ok(true)
}

///|
fn NativeClientMockModelWork::advance_local_observation_scan(
  self : Self,
  scan : @execution.CompletedRelationIdentityScan,
) -> Result[
  @execution.CompletedRelationExportReceipt?,
  NativeClientMockModelIssue,
] {
  guard self.observation_issuer_capacity() is Some(base) &&
    @execution.completed_relation_identity_scan_next_construction_capacity(scan)
    is Some(next) &&
    @execution.add_execution_capacity(base, next) is Some(required) else {
    return Err(Encoding)
  }
  match self.grow_observation_capacity(required) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // The Core continuation yields BEFORE a later constructor exceeds these
  // already held bytes. Current/Source is checked once per bounded advance,
  // not again for every covered internal frame.
  let retained = self.publication_retained -
    @execution.execution_capacity_retained_bytes(base)
  let execution = self.publication_execution -
    @execution.execution_capacity_execution_bytes(base)
  guard @execution.execution_capacity(
      Int64::min(retained, execution),
      execution,
    )
    is Some(available) else {
    return Err(Encoding)
  }
  let (done, _) = match
    @execution.advance_completed_relation_identity_scan(
      scan,
      31,
      construction_capacity=Some(available),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Model(@infer.IdentityExport(issue)))
  }
  if !done {
    return Ok(None)
  }
  let receipt = match @execution.finish_completed_relation_identity_scan(scan) {
    Ok(value) => value
    Err(issue) => return Err(Model(@infer.IdentityExport(issue)))
  }
  self.local_receipt = Some(receipt)
  Ok(Some(receipt))
}

///|
/// This body is a semantic dependency, not its original issuer or permission.
/// Keep the same Work/output/complete issuer until all actual aliases retire.
pub fn NativeClientMockModelWork::local_observation_original(
  self : Self,
) -> @publication.CapturedEffectDependencyBody? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.local_observation is Some(observation) else {
    return None
  }
  @infer.original_local_model_observation_body(observation)
}

///|
/// Original raw outcomes and schema emitted during the SAME local scan. The
/// caller retains these aliases until before Work returns its publication
/// backing. They are semantic DATA, not physical custody or another issuer.
pub fn NativeClientMockModelWork::local_observation_dependency_bodies(
  self : Self,
) -> Array[(String, String)]? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.local_scan is Some(scan) &&
    self.local_receipt is Some(receipt) &&
    self.local_observation is Some(observation) else {
    return None
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  guard @infer.original_local_model_observation_input_bodies(observation)
    is Some(bodies) &&
    @execution.completed_relation_identity_scan_body(scan, receipt)
    is Some(body) else {
    return None
  }
  bodies.push(("relation_value", body))
  bodies.push(
    (
      "relation_schema",
      @execution.relation_schema_wire(
        @execution.completed_relation_export_schema_identity(receipt),
      ),
    ),
  )
  Some(bodies)
}

///|
/// Original input and outcome scans supply their own CIDs with the bodies.
/// No dependency admission may guess an identity from a body name or omit it
/// for a hashed relation. Existing pair-only readers remain unchanged.
pub fn NativeClientMockModelWork::local_observation_dependency_originals(
  self : Self,
) -> Array[(String, String, String)]? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.local_scan is Some(scan) &&
    self.local_receipt is Some(receipt) &&
    self.local_observation is Some(observation) else {
    return None
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  guard @infer.original_local_model_observation_input_dependency_bodies(
      observation,
    )
    is Some(bodies) &&
    @execution.completed_relation_identity_scan_body(scan, receipt)
    is Some(body) else {
    return None
  }
  bodies.push(
    (
      "relation_value",
      @execution.logical_relation_cid(
        @execution.completed_relation_export_identity(receipt),
      ),
      body,
    ),
  )
  let schema = @execution.completed_relation_export_schema_identity(receipt)
  bodies.push(
    (
      "relation_schema",
      @execution.relation_schema_cid(schema),
      @execution.relation_schema_wire(schema),
    ),
  )
  // The Core current observation may call out. Finish with this SAME Work's
  // noncallback alias/retirement fence, never another permission observation.
  guard !self.closing &&
    !self.closed &&
    self.local_scan is Some(actual_scan) &&
    physical_equal(actual_scan, scan) &&
    self.local_receipt is Some(actual_receipt) &&
    physical_equal(actual_receipt, receipt) &&
    self.local_observation is Some(actual_observation) &&
    physical_equal(actual_observation, observation) else {
    return None
  }
  Some(bodies)
}

///|
/// Complete Model Unit provenance from this original Work. No second output
/// use, Model/Source execution or resource owner is created by this projection.
fn NativeClientMockModelWork::local_effect_model_unit_acquired_evidence(
  self : Self,
  unit : @infer.LocalModelUnitObservation,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  imports~ : @host.ClientEffectImportedEvidence?,
  before_inventory~ : ((Int64) -> Bool)? = None,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  @host.ClientEffectModelUnitAcquisition,
  @host.ClientEffectAcquiredEvidenceIssue,
] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.local_observation is Some(observation) &&
    unit.contains(observation) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  if before_inventory is Some(fund) {
    guard unit.input_count() is Some(count) &&
      fund(count) &&
      !self.closing &&
      !self.closed &&
      self.local_observation is Some(current) &&
      physical_equal(current, observation) else {
      return Err(Invocation(Encoding))
    }
  }
  let funded = match before_body {
    None => None
    Some(fund) =>
      Some((kind, geometry) => {
        fund(kind, geometry) &&
        !self.closing &&
        !self.closed &&
        self.local_observation
        .map(current => physical_equal(current, observation))
        .unwrap_or(false)
      })
  }
  let result = @infer.issue_original_local_model_unit_acquired_evidence(
    unit, retention, imports, max_bytes, max_nodes, max_depth, funded,
  )
  if self.closing ||
    self.closed ||
    !self.local_observation
    .map(value => physical_equal(value, observation))
    .unwrap_or(false) {
    return Err(Invocation(ForeignCapturedInput))
  }
  result
}

///|
pub(all) enum NativeLocalEffectSourceIdentityIssue {
  Read(@host.ClientModelReadPreparationIssue)
  Capture(@execution_query.CapturedSourceIssue)
  Logical(@host.ClientCapturedSourceLogicalIssue)
  Observation(@rows.RowHostIssue)
  CatalogObservation(@resident.ResidentSourcePublicationObservationIssue)
  Installed(@local.ClientInstalledManagedRunIssue)
  Ledger(@resources.LedgerIssue)
  Invocation(@local.ClientClosedValuesPreparationIssue)
  Content(NativeTerminalContentIssue)
  Coverage
}

///|
// The caller retains this reservation on the original managed Run until
// the publication consumer and the Source captures have released their aliases.
pub struct NativeLocalFileEffectEvidence {
  ledger : @resources.Ledger
  capacity : @resources.CapacityReservation
  captures : Array[@execution_query.CapturedInputSource]
  identities : Array[@execution_query.CapturedSourceRelationIdentity]
  logicals : Array[@publication.RunEvidenceValue]
  observations : Array[@publication.RunEvidenceValue]
  mut scan : @execution_query.CapturedSourceCellIdentityScan?
  mut content_inputs : (
    @host.ClientEffectSourceUnitInputs,
    String,
    String,
    String,
  )?
  mut _retained_publication : @host.ClientEffectDirectSourcesPublication?
  mut _retained_values_publication : @host.ClientEffectInvocationOriginal?
  mut keyed_publication : (
    @host.ClientKeyedLookupInput,
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  )?
  mut retained : Int64
  mut retained_source_metadata : Int64
  mut reserved_r : Int64
  mut reserved_e : Int64
}

///|
pub fn NativeLocalFileEffectEvidence::publication_originals(
  self : Self,
) -> (@publication.RunEvidenceValue, @publication.PublicationContract)? {
  if self.keyed_publication is Some((_, observation, invocation)) {
    return Some((observation, invocation))
  }
  match (self._retained_publication, self._retained_values_publication) {
    (Some(publication), None) =>
      Some(
        (
          @host.client_effect_direct_sources_publication_observation(
            publication,
          ),
          @host.client_effect_direct_sources_publication_invocation(publication),
        ),
      )
    (None, Some(publication)) =>
      Some(
        (
          @host.client_effect_invocation_original_observation(publication),
          @host.client_effect_invocation_original_invocation(publication),
        ),
      )
    _ => None
  }
}

///|
priv suberror LocalDirectSourceEvidenceStop {
  LocalDirectSourceEvidenceStop(NativeLocalEffectSourceIdentityIssue)
}

///|
fn[T] direct_source_original(
  value : Result[T, NativeLocalEffectSourceIdentityIssue],
) -> T raise LocalDirectSourceEvidenceStop {
  match value {
    Ok(original) => original
    Err(issue) => raise LocalDirectSourceEvidenceStop(issue)
  }
}

///|
fn NativeLocalEffectCompilation::reserve_file_effect_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  bytes : Int64,
  retain : (NativeLocalFileEffectEvidence) -> Unit,
) -> NativeLocalFileEffectEvidence raise LocalDirectSourceEvidenceStop {
  let ledger = direct_source_original(
    @local.installed_effect_managed_sources_ledger(
      run,
      self.materials.prepared,
      self.request,
    ).map_err(issue => Installed(issue)),
  )
  let capacity = direct_source_original(
    @resources.reserve_capacity(ledger, bytes, bytes).map_err(issue => {
      Ledger(issue)
    }),
  )
  let held : NativeLocalFileEffectEvidence = {
    ledger,
    capacity,
    captures: [],
    identities: [],
    logicals: [],
    observations: [],
    scan: None,
    content_inputs: None,
    _retained_publication: None,
    _retained_values_publication: None,
    keyed_publication: None,
    retained: bytes,
    retained_source_metadata: 0L,
    reserved_r: bytes,
    reserved_e: bytes,
  }
  retain(held)
  held
}

///|
fn NativeLocalFileEffectEvidence::grow(
  self : Self,
  next : @execution.ExecutionCapacity,
) -> Unit raise LocalDirectSourceEvidenceStop {
  guard @execution.checked_preparation_add_product(
      self.retained,
      @execution.execution_capacity_retained_bytes(next),
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      self.retained,
      @execution.execution_capacity_execution_bytes(next),
      1L,
    )
    is Some(e) else {
    raise LocalDirectSourceEvidenceStop(Coverage)
  }
  let r = Int64::max(self.reserved_r, r)
  let e = Int64::max(self.reserved_e, e)
  if r > self.reserved_r || e > self.reserved_e {
    direct_source_original(
      @resources.grow_capacity_reservation(self.ledger, self.capacity, r, e).map_err(issue => {
          Ledger(issue)
        },
      ),
    )
    self.reserved_r = r
    self.reserved_e = e
  }
}

///|
fn NativeLocalFileEffectEvidence::identify(
  self : Self,
  source : @execution_query.CapturedInputSource,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload : @execution.RowWireLimits,
  logical : @execution.RowWireLimits,
  schema : @execution.RelationSchemaIdentityLimits,
) -> @execution_query.CapturedSourceRelationIdentity raise LocalDirectSourceEvidenceStop {
  guard @execution_query.captured_source_cell_identity_start_capacity(source)
    is Some(initial) &&
    @execution_query.captured_source_cell_identity_workspace_slots(
      source, values, payload, logical,
    )
    is Some(slots) else {
    raise LocalDirectSourceEvidenceStop(Coverage)
  }
  self.grow(initial)
  let scan = direct_source_original(
    @execution_query.start_captured_source_cell_identity(
      source,
      max_rows,
      values,
      payload,
      logical,
      schema,
      values.max_work,
      slots,
      // The retained dependency has a different ceiling from the acquired rows.
      Int32::min(
        payload.max_bytes,
        @execution_query.CAPTURED_SOURCE_MAX_DEPENDENCY_BODY_BYTES,
      ),
    ).map_err(issue => Capture(issue)),
  )
  self.scan = Some(scan)
  direct_source_original(
    @execution_query.drive_captured_source_cell_identity(
      scan,
      next => {
        self.grow(next) catch {
          LocalDirectSourceEvidenceStop(issue) => return Err(issue)
        }
        Ok(())
      },
      () => Coverage,
      issue => Capture(issue),
    ),
  )
  let identity = direct_source_original(
    @execution_query.finish_captured_source_cell_identity(scan).map_err(issue => {
      Capture(issue)
    }),
  )
  self.scan = None
  self.identities.push(identity)
  guard @execution_query.captured_source_relation_identity_retained_capacity(
      identity,
    )
    is Some(capacity) &&
    @execution.checked_preparation_add_product(
      self.retained,
      @execution.execution_capacity_retained_bytes(capacity),
      1L,
    )
    is Some(retained) &&
    retained <= self.reserved_r &&
    retained <= self.reserved_e else {
    raise LocalDirectSourceEvidenceStop(Coverage)
  }
  self.retained = retained
  identity
}

///|
const FILE_EFFECT_EVIDENCE_BYTES : Int32 = 16384

///|
const FILE_EFFECT_EVIDENCE_NODES : Int32 = 1024

///|
// Source evidence already passed the original RowRun seal. Retain any excess
// over the Source evidence construction quote on the same Effect reservation.
fn NativeLocalFileEffectEvidence::retain_source_metadata(
  self : Self,
) -> Unit raise LocalDirectSourceEvidenceStop {
  guard @host.client_invocation_source_metadata_growth(
      self.observations,
      FILE_EFFECT_EVIDENCE_BYTES,
      FILE_EFFECT_EVIDENCE_NODES,
    )
    is Some(additional) &&
    @execution.checked_preparation_add_product(self.retained, additional, 1L)
    is Some(retained) else {
    raise LocalDirectSourceEvidenceStop(Coverage)
  }
  if additional > 0L {
    self.grow(@execution.execution_capacity(additional, additional).unwrap())
    self.retained = retained
  }
  self.retained_source_metadata = additional
}

///|
// The checked occurrence census determines multiplicity. The separate
// protocol limits bound each evidence body and the final observation.
fn file_effect_source_evidence_bytes(count : Int32) -> Int64? {
  // Source logical and physical evidence, final observation and Invocation
  // coexist. Include returned arrays, the Common issuer's joined input view
  // and nominal wrappers, while the actual captured rows stay on their Reads.
  let copies = 2L * count.to_int64() + 2L
  guard count > 0 &&
    copies <= 2147483647L &&
    @execution.preparation_array_representation(8L, 8L * count.to_int64(), true)
    is Some(arrays) &&
    @execution.preparation_representation_cost({
      record_headers: 19L + arrays.record_headers + 4L * count.to_int64(),
      reference_slots: 44L + arrays.reference_slots + 8L * count.to_int64(),
      scalar_words: 21L + arrays.scalar_words + 4L * count.to_int64(),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @host.client_protocol_metadata_construction_bytes(
      FILE_EFFECT_EVIDENCE_BYTES,
      FILE_EFFECT_EVIDENCE_NODES.to_int64(),
      copies=copies.to_int(),
      extra_controls=controls,
    )
    is Some((metadata, _)) else {
    return None
  }
  Some(metadata)
}

///|
fn NativeLocalEffectCompilation::collect_file_effect_source_evidence(
  first : Self,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  graph : @strategy.CheckedDAG,
  captured_inputs : Array[@rows.RowCapturedInput],
  input_originals : Array[NativeLocalFileEffectSourceOriginal],
  completed : String,
  retain : (NativeLocalFileEffectEvidence) -> Unit,
  expected_occurrences : Int32,
  restored~ : Array[NativeRecoveredEffectQuery],
  restored_limits~ : (Int32) -> @resident.ResidentSourceIdentityLimits?,
) -> Result[NativeLocalFileEffectEvidence, NativeLocalEffectSourceIdentityIssue] {
  try {
    let count = captured_inputs.length() + restored.length()
    let prepared = first.materials.prepared
    guard count > 0 &&
      count <= expected_occurrences &&
      captured_inputs.length() == input_originals.length() &&
      @local.prepared_installed_effect_source_occurrences(
        plan,
        prepared,
        first.request,
      )
      is Ok(Some(occurrences)) &&
      @host.client_direct_acquisition_occurrence_count(occurrences) ==
      expected_occurrences else {
      return Err(Coverage)
    }
    guard file_effect_source_evidence_bytes(count) is Some(metadata) else {
      return Err(Coverage)
    }
    let held = first.reserve_file_effect_evidence(run, metadata, retain)
    let scope = @host.client_request_authority_scope_cid(first.request)
    for index in 0..<count {
      guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
        is Some((_, _, task)) else {
        return Err(Coverage)
      }
      if restored.get(index) is Some(saved) {
        guard saved.task == task &&
          physical_equal(saved.ledger, held.ledger) &&
          saved.matches_plan(plan, index) &&
          @local.accounted_client_source_capture_source(saved.capture)
          is Some(source) &&
          restored_limits(index) is Some(limits) else {
          return Err(Coverage)
        }
        held.captures.push(source)
        let identity = held.identify(
          source,
          limits.max_rows,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
        )
        let (logical, observed) = direct_source_original(
          saved.restore_evidence(
            graph,
            source,
            identity,
            task,
            FILE_EFFECT_EVIDENCE_BYTES,
            FILE_EFFECT_EVIDENCE_NODES,
            limits.logical_wire.max_depth,
            extra => {
              guard @execution.checked_preparation_add_product(
                  held.retained_source_metadata,
                  extra,
                  1L,
                )
                is Some(total) &&
                @execution.execution_capacity(total, total) is Some(extent) else {
                return false
              }
              held.grow(extent) catch {
                _ => return false
              }
              held.retained_source_metadata = total
              true
            },
          ),
        )
        held.logicals.push(logical)
        held.observations.push(observed)
        continue
      }
      let live_index = index - restored.length()
      let input = captured_inputs[live_index]
      let entry = input_originals[live_index]
      guard @rows.row_captured_input_source(input) is Some(source) else {
        return Err(Coverage)
      }
      let limits = match entry {
        BorrowedQueryEffectInput(original, requirement) => {
          guard @rows.row_captured_query_matches(
              input,
              held.ledger,
              task,
              requirement,
            ) &&
            @local.prepared_installed_effect_managed_query_requirement(
              plan, index,
            )
            is Ok(planned) &&
            physical_equal(planned, requirement) else {
            return Err(Coverage)
          }
          original.query_identity_limits()
        }
        WholeEffectInput(_, acquisition) =>
          effect_source_identity_limits(
            @rows.row_input_acquisition_limits(acquisition),
          )
        QueryEffectInput(_, bounds) => effect_source_identity_limits(bounds)
      }
      held.captures.push(source)
      let identity = held.identify(
        source,
        limits.max_rows,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
      )
      let (logical, observation) = direct_source_original(
        entry.issue_original_evidence(
          graph, input, source, identity, task, scope, completed,
        ),
      )
      held.logicals.push(logical)
      held.observations.push(observation)
    }
    held.retain_source_metadata()
    Ok(held)
  } catch {
    LocalDirectSourceEvidenceStop(issue) => Err(issue)
  }
}

///|
fn NativeLocalEffectCompilation::issue_file_effect_source_evidence(
  first : Self,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  bound : @host.PreparedClientEffectRun,
  captured : @strategy.CapturedEffectRunDAG,
  captured_inputs : Array[@rows.RowCapturedInput],
  input_originals : Array[NativeLocalFileEffectSourceOriginal],
  started : String,
  completed : String,
  retain : (NativeLocalFileEffectEvidence) -> Unit,
  restored : Array[NativeRecoveredEffectQuery],
  restored_limits : (Int32) -> @resident.ResidentSourceIdentityLimits?,
) -> Result[NativeLocalFileEffectEvidence, NativeLocalEffectSourceIdentityIssue] {
  try {
    let graph = @strategy.captured_dag_graph(
      @strategy.captured_effect_run_dag(captured),
    )
    let held = direct_source_original(
      first.collect_file_effect_source_evidence(
        run,
        plan,
        graph,
        captured_inputs,
        input_originals,
        completed,
        retain,
        captured_inputs.length() + restored.length(),
        restored~,
        restored_limits~,
      ),
    )
    let scope = @host.client_request_authority_scope_cid(first.request)
    let prepared = first.materials.prepared
    guard @host.prepared_client_effect_publication_data_policy_cid(prepared)
      is Some(policy) else {
      return Err(Coverage)
    }
    direct_source_original(
      first
      .retain_original_operation_controls(run, plan)
      .map_err(issue => Installed(issue)),
    )
    |> ignore
    if @local.installed_effect_managed_plan_has_content(plan) {
      let originals = direct_source_original(
        @local.prepare_installed_effect_source_unit_inputs(
          plan,
          prepared,
          first.request,
          first.allowed.compilation,
          @host.client_effect_allowed_run_admission(first.allowed),
          first.definition,
          held.captures,
          held.identities,
          held.observations,
          held.logicals,
          scope,
          policy,
          FILE_EFFECT_EVIDENCE_BYTES,
          FILE_EFFECT_EVIDENCE_NODES,
          20,
          retained_source_metadata=held.retained_source_metadata,
        ).map_err(issue => Invocation(PublicationInvocation(issue))),
      )
      held.content_inputs = Some((originals, scope, started, completed))
      return Ok(held)
    }
    let publication = direct_source_original(
      @local.issue_installed_effect_direct_sources_invocation(
        run,
        prepared,
        first.request,
        plan,
        bound,
        captured,
        first.allowed.compilation,
        @host.client_effect_allowed_run_admission(first.allowed),
        first.definition,
        held.captures,
        held.identities,
        held.observations,
        held.logicals,
        scope,
        policy,
        started,
        completed,
        FILE_EFFECT_EVIDENCE_BYTES,
        FILE_EFFECT_EVIDENCE_NODES,
        20,
        retained_source_metadata=held.retained_source_metadata,
      ).map_err(issue => Invocation(issue)),
    )
    held._retained_publication = Some(publication)
    Ok(held)
  } catch {
    LocalDirectSourceEvidenceStop(issue) => Err(issue)
  }
}

///|
// Registered target constructors borrow their synchronous workspace after
// proposal construction has returned its workspace on the same Run.
fn NativeLocalEffectCompilation::retain_original_operation_controls(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Result[
  @local.ClientInstalledEffectManagedPlan,
  @local.ClientInstalledManagedRunIssue,
] {
  let prepared = self.materials.prepared
  let request = self.request
  if @local.installed_effect_managed_plan_has_host_input(plan) {
    @local.retain_installed_effect_operation_controls_before_construction(
      run, prepared, request, plan,
    )
  } else {
    @local.begin_installed_effect_operation_controls(
      run, prepared, request, plan,
    )
  }
}

///|
// The actual managed Run receives the Common no-external-source Observation
// Set. Its pinned compilation and same checked DAG must agree before binding.
pub fn NativeLocalEffectCompilation::issue_file_effect_values_evidence(
  first : Self,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  bound : @host.PreparedClientEffectRun,
  captured : @strategy.CapturedEffectRunDAG,
  result_policy_cid : String,
  retain : (NativeLocalFileEffectEvidence) -> Unit,
) -> Result[NativeLocalFileEffectEvidence, NativeLocalEffectSourceIdentityIssue] {
  let prepared = first.materials.prepared
  guard @host.client_protocol_metadata_construction_bytes(
      16384,
      1024L,
      copies=2,
    )
    is Some((metadata, _)) else {
    return Err(Coverage)
  }
  try {
    let held = first.reserve_file_effect_evidence(run, metadata, retain)
    direct_source_original(
      first
      .retain_original_operation_controls(run, plan)
      .map_err(issue => Installed(issue)),
    )
    |> ignore
    if @local.installed_effect_managed_plan_has_content(plan) {
      // The checked Content task will issue the invocation with
      // its actual byte-generation evidence before any proposal is built.
      return Ok(held)
    }
    let original = direct_source_original(
      @host.issue_client_effect_source_free_invocation_original(
        first.allowed.compilation,
        result_policy_cid,
        16384,
        1024,
        20,
      ).map_err(issue => Invocation(PublicationInvocation(issue))),
    )
    held._retained_values_publication = Some(original)
    direct_source_original(
      @local.bind_installed_effect_original_invocation(
        run,
        prepared,
        first.request,
        plan,
        bound,
        captured,
        first.allowed.compilation,
        @host.client_effect_allowed_run_admission(first.allowed),
        first.definition,
        original,
      ).map_err(issue => Invocation(issue)),
    )
    |> ignore
    Ok(held)
  } catch {
    LocalDirectSourceEvidenceStop(issue) => Err(issue)
  }
}

///|
/// Stop an uncompleted cell scan before its physical Source is released.
pub fn NativeLocalFileEffectEvidence::stop_scan(self : Self) -> Bool {
  if self.scan is Some(scan) {
    if !@execution_query.cancel_captured_source_cell_identity(scan) {
      return false
    }
    self.scan = None
  }
  true
}

///|
/// Return the metadata reservation after the captured consumers have retired.
pub fn NativeLocalFileEffectEvidence::close(
  self : Self,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  if self.scan is Some(_) {
    return Err(Coverage)
  }
  self._retained_publication = None
  self.content_inputs = None
  self._retained_values_publication = None
  self.keyed_publication = None
  self.captures.clear()
  self.captures.shrink_to_fit()
  self.identities.clear()
  self.identities.shrink_to_fit()
  self.logicals.clear()
  self.logicals.shrink_to_fit()
  self.observations.clear()
  self.observations.shrink_to_fit()
  @resources.settle_capacity(self.ledger, self.capacity).map_err(issue => {
    Ledger(issue)
  })
}

///|
fn effect_source_identity_limits(
  bounds : @rows.RowInputLimits,
) -> @resident.ResidentSourceIdentityLimits {
  let wire = bounds.wire
  {
    max_rows: bounds.max_rows,
    values: bounds.retention,
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: wire.max_columns,
      max_bytes: wire.max_bytes,
      max_nodes: wire.max_nodes,
      max_depth: wire.max_depth,
    },
  }
}

///|
fn NativeLocalFileEffectSourceOriginal::issue_original_evidence(
  self : Self,
  graph : @strategy.CheckedDAG,
  input : @rows.RowCapturedInput,
  source : @execution_query.CapturedInputSource,
  identity : @execution_query.CapturedSourceRelationIdentity,
  task : Int32,
  authority : String,
  completed : String,
) -> Result[
  (@publication.RunEvidenceValue, @publication.RunEvidenceValue),
  NativeLocalEffectSourceIdentityIssue,
] {
  let logical = match
    (match self {
      WholeEffectInput(capacity, _) =>
        @host.issue_captured_whole_source_input_logical(
          graph,
          source,
          identity,
          capacity,
          task~,
        )
      QueryEffectInput(acquisition, _) =>
        @host.issue_captured_source_input_logical(
          graph,
          source,
          identity,
          @rows.row_acquisition_requirement(acquisition),
          task~,
        )
      BorrowedQueryEffectInput(_, requirement) =>
        @host.issue_captured_source_input_logical(
          graph,
          source,
          identity,
          requirement,
          task~,
        )
    }) {
    Ok(value) => value
    Err(issue) => return Err(Logical(issue))
  }
  let observation : Result[
    @publication.RunEvidenceValue,
    NativeLocalEffectSourceIdentityIssue,
  ] = match self {
    WholeEffectInput(_, acquisition) => {
      guard @rows.row_captured_input_live_capture(input) is Some(physical) else {
        return Err(Coverage)
      }
      let facts = @rows.row_input_acquisition_facts(acquisition)
      @rows.issue_row_input_source_evidence(
        acquisition,
        physical,
        identity,
        logical,
        authority,
        facts.source_data_policy_cid,
        completed,
      ).map_err(issue => Observation(issue))
    }
    QueryEffectInput(acquisition, _) => {
      guard @rows.row_captured_input_live_capture(input) is Some(physical) &&
        @planning.query_requirement_source_evidence_facts(
          @rows.row_acquisition_requirement(acquisition),
        )
        is Some(facts) else {
        return Err(Coverage)
      }
      @rows.issue_row_source_evidence(
        acquisition,
        physical,
        identity,
        logical,
        authority,
        facts.source_data_policy_cid,
        completed,
      ).map_err(issue => Observation(issue))
    }
    BorrowedQueryEffectInput(origin, requirement) => {
      guard @planning.query_requirement_source_evidence_facts(requirement)
        is Some(facts) else {
        return Err(Coverage)
      }
      origin
      .query_publication_evidence(
        identity,
        logical,
        authority,
        facts.source_data_policy_cid,
        completed,
      )
      .map_err(issue => CatalogObservation(issue))
    }
  }
  observation.map(value => (logical, value))
}

///|
fn NativeRegisteredEffectInput::identity_limits(
  self : Self,
) -> @resident.ResidentSourceIdentityLimits? {
  match self {
    ResidentQuery(query) =>
      query.selection.val.map(pair => pair.1.original.query_identity_limits())
    DeclaredFile(file) =>
      Some(effect_source_identity_limits(file._retained_profile.input_limits))
    SiteRows(site) =>
      Some(effect_source_identity_limits(site.profile.input_limits))
  }
}

///|
/// Both Model and Effect resume derive logical evidence again from the
/// authenticated custody receipt and the same live captured input.
fn NativeRecoveredEffectQuery::restore_evidence(
  self : Self,
  graph : @strategy.CheckedDAG,
  source : @execution_query.CapturedInputSource,
  identity : @execution_query.CapturedSourceRelationIdentity,
  task : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund : (Int64) -> Bool raise?,
) -> Result[
  (@publication.RunEvidenceValue, @publication.RunEvidenceValue),
  NativeLocalEffectSourceIdentityIssue,
] raise? {
  let issued = match self.original {
    Query(requirement) =>
      @host.issue_captured_source_input_logical(
        graph,
        source,
        identity,
        requirement,
        task~,
      )
    Whole(acquisition) =>
      @host.issue_captured_whole_source_input_logical(
        graph,
        source,
        identity,
        acquisition,
        task~,
      )
  }
  match issued {
    Err(issue) => Err(Logical(issue))
    Ok(logical) => {
      guard @publication.run_evidence_value_json(logical) == self.logical &&
        @host.restore_client_invocation_source_evidence(
          self.evidence,
          max_bytes,
          max_nodes,
          max_depth,
          fund,
        )
        is Some(observation) else {
        return Err(Coverage)
      }
      Ok((logical, observation))
    }
  }
}

///|
/// Issue the same Source evidence for a placed File producer and final publication.
fn issue_original_query_file_evidence(
  graph : @strategy.CheckedDAG,
  task : Int32,
  acquisition : @rows.RowAcquisition,
  captured : @rows.RowSourceCapture,
  input : @execution_query.CapturedInputSource,
  identity : @execution_query.CapturedSourceRelationIdentity,
  scope : String,
  completed : String,
) -> Result[
  (@publication.RunEvidenceValue, @publication.RunEvidenceValue),
  NativeClientSourceWorkIssue,
] {
  issue_original_query_capture_evidence(
    graph,
    task,
    @rows.row_acquisition_requirement(acquisition),
    input,
    identity,
    (identity, logical, policy) => {
      @rows.issue_row_source_evidence(
        acquisition, captured, identity, logical, scope, policy, completed,
      ).map_err(issue => SourceEvidence(issue))
    },
  )
}

///|
fn issue_original_query_capture_evidence(
  graph : @strategy.CheckedDAG,
  task : Int32,
  requirement : @planning.QueryRequirement,
  input : @execution_query.CapturedInputSource,
  identity : @execution_query.CapturedSourceRelationIdentity,
  issue_evidence : (
    @execution_query.CapturedSourceRelationIdentity,
    @publication.RunEvidenceValue,
    String,
  ) -> Result[@publication.RunEvidenceValue, NativeClientSourceWorkIssue],
) -> Result[
  (@publication.RunEvidenceValue, @publication.RunEvidenceValue),
  NativeClientSourceWorkIssue,
] {
  let logical = match
    @host.issue_captured_source_input_logical(
      graph,
      input,
      identity,
      requirement,
      task~,
    ) {
    Err(issue) => return Err(InputLogical(issue))
    Ok(value) => value
  }
  guard @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) else {
    return Err(Configuration)
  }
  issue_evidence(identity, logical, facts.source_data_policy_cid).map(evidence => {
    (logical, evidence)
  })
}

///|
fn query_file_row_evidence_limits(
  input : @execution_query.CapturedInputSource,
  acquisition : @rows.RowAcquisition,
) -> Result[
  @host.PublicationOutputExportLimits,
  @local.ClientSourceCaptureIssue,
] {
  let bounds = @rows.row_query_acquisition_completion_limits(acquisition)
  @local.client_adopted_source_transfer_export_limits(
    input,
    acquisition,
    bounds.retention.retained_wire_bytes,
    @execution_query.CAPTURED_SOURCE_MAX_DEPENDENCY_BODY_BYTES,
  )
}

///|
/// Use the original Query receipt for both Local result publication and
/// Model input evidence. Borrowed rows retain the receipt of their provider.
fn NativeClientRelationFileWork::query_file_source_evidence(
  self : Self,
  plan : @local.ClientInstalledManagedCapturePlan,
  run : @strategy.CapturedDAG,
  index : Int32,
  task : Int32,
  captured : NativeRelationSourceCapture,
  input : @execution_query.CapturedInputSource,
  metadata : Int64,
  scope : String,
  completed : String,
  result_limits : @host.PublicationOutputExportLimits,
  model_source_bindings~ : Int32,
) -> Result[
  (
    @execution_query.CapturedSourceRelationIdentity,
    @planning.QueryRequirement,
    @publication.RunEvidenceValue,
    @publication.RunEvidenceValue,
  ),
  NativeClientSourceWorkIssue,
] {
  let (requirement, bounds, evidence_for) = match captured {
    RowCapture(row) => {
      guard @local.prepared_installed_managed_capture_acquisition(plan, index)
        is Some(acquisition) else {
        return Err(Configuration)
      }
      guard query_file_row_evidence_limits(input, acquisition)
        is Ok(export_limits) else {
        return Err(Configuration)
      }
      (
        @rows.row_acquisition_requirement(acquisition),
        export_limits,
        (identity, logical, policy) => {
          @rows.issue_row_source_evidence(
            acquisition, row, identity, logical, scope, policy, completed,
          ).map_err(issue => SourceEvidence(issue))
        },
      )
    }
    BorrowedCapture(original) => {
      guard self.access.source is ManagedRelationFiles(_, sources, _) &&
        sources.get(index) is Some({ input: BorrowInput(source), }) else {
        return Err(Configuration)
      }
      (
        source.original.requirement(),
        original.query_publication_limits(result_limits),
        (identity, logical, policy) => {
          original
          .query_publication_evidence(
            identity, logical, scope, policy, completed,
          )
          .map_err(issue => Observation(issue))
        },
      )
    }
    RestoredCapture(_) => return Err(FileWorkSourceBinding)
  }
  let identity = match
    self.scan_file_identity(
      input,
      metadata,
      bounds.max_rows,
      bounds.values,
      bounds.payload_wire,
      bounds.logical_wire,
      bounds.schema,
      bounds.max_batch_bytes,
      model_source_bindings~,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  issue_original_query_capture_evidence(
    @strategy.captured_dag_graph(run),
    task,
    requirement,
    input,
    identity,
    evidence_for,
  ).map(pair => (identity, requirement, pair.0, pair.1))
}

///|
priv struct NativeFilePublicationSources {
  captures : Array[@execution_query.CapturedInputSource]
  identities : Array[@execution_query.CapturedSourceRelationIdentity]
  requirements : Array[@planning.QueryRequirement]
  evidences : Array[@publication.RunEvidenceValue]
  logicals : Array[@publication.RunEvidenceValue]
  keyed : @host.ClientKeyedLookupObservation?
  scope : String
  policy : String
  started : String
  completed : String
  retained_source_metadata : Int64
}

///|
// Exact Query originals for EVERY capture, never a selected primary source.
// One synchronous identity scan is retained before each fallible advance;
// already-completed evidence coexists in the same quoted metadata frontier.
fn NativeClientRelationFileWork::capture_managed_publication_sources(
  self : NativeClientRelationFileWork,
  owner : @local.ClientInstalledManagedRun,
  count : Int32,
  capture_at : (Int32) -> Result[
    NativeRelationSourceCapture,
    NativeClientSourceWorkIssue,
  ],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  result_controls : Int64,
) -> Result[NativeFilePublicationSources, NativeClientSourceWorkIssue] {
  guard self.run is Some(run) &&
    count > 0 &&
    count <= 1073741822 &&
    self.capture_times is Some((started, completed)) &&
    self.identity_scan is None &&
    @local.installed_managed_capture_plan(
      owner,
      self.prepared,
      self.start.request(),
    )
    is Ok(plan) &&
    count == @local.installed_plan_source_count(plan) &&
    @local.installed_managed_publication_limits(
      owner,
      self.prepared,
      max_wire_bytes,
    )
    is Some(result_limits) else {
    return Err(Configuration)
  }
  let source_count = count.to_int64() +
    (if self.keyed_lookup is Some(_) { 1L } else { 0L })
  let copies = 2L * source_count + 3L
  guard copies <= 2147483647L else { return Err(Configuration) }
  // Two original artifacts per Source plus observation/invocation/retention;
  // the independently funded Work vectors and source/scan payloads stay live.
  guard @host.client_source_receipt_inventory_controls(count.to_int64())
    is Some(receipts) &&
    @execution.preparation_representation_cost({
      record_headers: 16L + 9L * source_count + receipts.record_headers,
      reference_slots: 45L + 5L * source_count + receipts.reference_slots,
      scalar_words: 21L + 11L * source_count + receipts.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(controls, result_controls, 1L)
    is Some(controls) &&
    @host.client_protocol_metadata_construction_bytes(
      max_wire_bytes,
      max_nodes.to_int64(),
      copies=copies.to_int(),
      extra_controls=controls,
    )
    is Some((metadata, _)) else {
    return Err(Configuration)
  }
  // No new arrays/identity serialization before the selected original body
  // grows through its actual native backing/current boundary.
  let first_capture = match capture_at(0) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let ledger = @strategy.captured_dag_ledger(run)
  let first_input = match first_capture.original_input(ledger) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let (policy, scope) = match
    self.begin_file_identity_publication(first_input, metadata) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let captures = []
  let identities = []
  let requirements = []
  let evidences = []
  let logicals = []
  for index in 0..<count {
    match self.require_current() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let captured = if index == 0 {
      first_capture
    } else {
      match capture_at(index) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
    }
    let input = match captured.original_input(ledger) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    guard @local.installed_managed_source_occurrence(
        owner,
        self.prepared,
        self.start.request(),
        index,
      )
      is Ok((_, _, task)) else {
      return Err(Configuration)
    }
    if @local.prepared_installed_managed_whole_source_capacity(plan, index)
      is Some(capacity) {
      guard captured is RowCapture(row) else { return Err(Configuration) }
      let acquisition = @local.installed_whole_source_acquisition(capacity)
      let original = @local.installed_whole_source_original(capacity)
      let (identity, logical) = match
        self.whole_input_identity(
          input,
          metadata,
          acquisition,
          original,
          task,
          @local.installed_whole_source_dependency_body_limit(capacity),
          model_source_bindings=0,
        ) {
        Err(issue) => return Err(issue)
        Ok(pair) => pair
      }
      let facts = @rows.row_input_acquisition_facts(acquisition)
      let evidence = match
        @rows.issue_row_input_source_evidence(
          acquisition,
          row,
          identity,
          logical,
          scope,
          facts.source_data_policy_cid,
          completed,
        ) {
        Err(issue) => return Err(SourceEvidence(issue))
        Ok(value) => value
      }
      captures.push(input)
      identities.push(identity)
      evidences.push(evidence)
      logicals.push(logical)
      continue
    }
    let (identity, requirement, logical, evidence) = match
      self.query_file_source_evidence(
        plan,
        run,
        index,
        task,
        captured,
        input,
        metadata,
        scope,
        completed,
        result_limits,
        model_source_bindings=0,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    captures.push(input)
    identities.push(identity)
    requirements.push(requirement)
    evidences.push(evidence)
    logicals.push(logical)
  }
  guard @local.installed_source_captures_match_run(
    plan,
    run,
    captures,
    after_completion=true,
  ) else {
    return Err(FileWorkSourceBinding)
  }
  let keyed = match self.keyed_lookup {
    Some(lookup) =>
      match
        @host.issue_client_keyed_lookup_observation(lookup, scope, completed) {
        Ok(original) => Some(original)
        Err(issue) => return Err(KeyedSource(issue))
      }
    None => None
  }
  let retained_source_metadata = match
    self.retain_invocation_source_metadata(
      evidences,
      max_wire_bytes,
      max_nodes,
      retained=0L,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    captures,
    identities,
    requirements,
    evidences,
    logicals,
    keyed,
    scope,
    policy,
    started,
    completed,
    retained_source_metadata,
  })
}

///|
fn NativeClientRelationFileWork::retain_source_publication_invocation(
  self : Self,
  sources : NativeFilePublicationSources,
  observation : @publication.RunEvidenceValue,
  invocation : @publication.PublicationContract,
) -> Result[
  (
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[String],
    String,
  ),
  NativeClientSourceWorkIssue,
] {
  let { identities, evidences, logicals, keyed, policy, .. } = sources
  let cids = @host.client_result_input_relation_cids(identities.iter())
  if keyed is Some(original) {
    guard @host.client_keyed_lookup_observation_originals(original)
      is Some((input, source, cid)) else {
      return Err(Configuration)
    }
    logicals.push(input)
    evidences.push(source)
    if !cids.contains(cid) {
      cids.push(cid)
    }
  }
  let original = (evidences, logicals, observation, invocation, cids, policy)
  self.publication_original = Some(original)
  self.require_current().map(_ => original)
}

///|
fn NativeRelationSourceCapture::original_input(
  self : Self,
  ledger : @resources.Ledger,
) -> Result[@execution_query.CapturedInputSource, NativeClientSourceWorkIssue] {
  match self {
    RowCapture(row) =>
      @rows.row_capture_source(row).map_err(issue => CaptureIdentity(issue))
    BorrowedCapture(opened) =>
      opened
      .original_capture(ledger)
      .map(value => value.1)
      .map_err(issue => Work(issue))
    RestoredCapture(capture, _) =>
      match @local.accounted_client_source_capture_source(capture) {
        Some(source) => Ok(source)
        None => Err(FileWorkSourceBinding)
      }
  }
}

///|
fn NativeClientRelationFileWork::begin_file_identity_publication(
  self : Self,
  first_input : @execution_query.CapturedInputSource,
  metadata : Int64,
) -> Result[(String, String), NativeClientSourceWorkIssue] {
  guard @execution_query.captured_source_cell_identity_start_capacity(
      first_input,
    )
    is Some(initial) else {
    return Err(Configuration)
  }
  match self.grow_publication_identity(metadata, initial) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let lookup = match self.access.lookup() {
    Err(issue) => return Err(OriginalOperation(issue))
    Ok(Retained(value)) => value
    Ok(_) => return Err(NeedsOriginalReconciliation)
  }
  let policy = match
    original_work_publication_policy(
      self.prepared,
      self.compiled,
      lookup,
      self.start.journal(),
    ) {
    Err(issue) => return Err(Journal(issue))
    Ok(value) => value
  }
  let scope = @host.client_request_authority_scope_cid(self.start.request())
  Ok((policy, scope))
}

///|
// A started scan stays with its owner until finish succeeds or Work.close
// cancels it. A failed reservation must leave it available to cleanup.
fn NativeClientRelationFileWork::scan_file_identity(
  self : Self,
  input : @execution_query.CapturedInputSource,
  metadata : Int64,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema : @execution.RelationSchemaIdentityLimits,
  body_limit : Int32,
  model_source_bindings~ : Int32,
) -> Result[
  @execution_query.CapturedSourceRelationIdentity,
  NativeClientSourceWorkIssue,
] {
  guard @execution_query.captured_source_cell_identity_start_capacity(input)
    is Some(start_capacity) &&
    @execution_query.captured_source_cell_identity_workspace_slots(
      input, values, payload_wire, logical_wire,
    )
    is Some(slots) else {
    return Err(Configuration)
  }
  match self.grow_publication_identity(metadata, start_capacity) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let scan = match
    @execution_query.start_captured_source_cell_identity(
      input,
      max_rows,
      values,
      payload_wire,
      logical_wire,
      schema,
      values.max_work,
      slots,
      // Ordinary publication retains identities, not dependency bodies.
      // The original Model bindings require both bodies on capture and replay.
      if model_source_bindings > 0 {
        body_limit
      } else {
        0
      },
    ) {
    Err(issue) => return Err(CaptureIdentity(issue))
    Ok(value) => value
  }
  self.identity_scan = Some(scan)
  match
    @execution_query.drive_captured_source_cell_identity(
      scan,
      next => self.grow_publication_identity(metadata, next),
      () => Configuration,
      issue => CaptureIdentity(issue),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let identity = match
    @execution_query.finish_captured_source_cell_identity(scan) {
    Err(issue) => return Err(CaptureIdentity(issue))
    Ok(value) => value
  }
  self.identity_scan = None
  Ok(identity)
}

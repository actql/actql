///|
// Resolve DATA from the SAME original acquisition and prepared Program. The
// physical Source-input graph preserves these task numbers/owners; this is
// neither a completion, a current observation nor permission to read again.
fn native_whole_source_publication_task(
  prepared : @host.PreparedClientProgram,
  original : @sourceviews.SourceAcquisition,
) -> Int32? {
  let stage = @sourceviews.declaration(
      @sourceviews.mode_input(@sourceviews.source_acquisition_mode(original)),
    ).stage_index
  let source_index = @sourceviews.source_acquisition_source_index(original)
  if !@host.client_source_acquisition_matches_program(
      prepared, stage, source_index, original,
    ) {
    return None
  }
  @strategy.graph_stage_operation_task(
    @host.prepared_client_graph(prepared),
    stage,
    0,
  )
}

///|
// The exact objects produced from the still-held physical captures, before
// choosing whether Source-only or Model observation owns the invocation.
priv struct NativeRelationFileWholeEvidence {
  receipts : Map[Int32, @host.ClientInferSourceReceipt]
  scope : String
  policy : String
  started : String
  completed : String
}

///|
fn NativeClientRelationFileWork::whole_input_identity(
  self : Self,
  input : @execution_query.CapturedInputSource,
  metadata : Int64,
  acquisition : @rows.RowInputAcquisition,
  original : @sourceviews.SourceAcquisition,
  task : Int32,
  dependency_limit : Int32,
  model_source_bindings~ : Int32,
) -> Result[
  (
    @execution_query.CapturedSourceRelationIdentity,
    @publication.RunEvidenceValue,
  ),
  NativeClientSourceWorkIssue,
] {
  let bounds = @rows.row_input_acquisition_limits(acquisition)
  let values = bounds.retention
  let wire = bounds.wire
  let identity = match
    self.scan_file_identity(
      input,
      metadata,
      bounds.max_rows,
      values,
      wire,
      wire,
      {
        max_fields: wire.max_columns,
        max_bytes: wire.max_bytes,
        max_nodes: wire.max_nodes,
        max_depth: wire.max_depth,
      },
      dependency_limit,
      model_source_bindings~,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }

  let logical = match
    @host.issue_selected_source_logical(
      self.run
      .map(@strategy.captured_dag_graph)
      .unwrap_or(@host.prepared_client_graph(self.prepared)),
      input,
      identity,
      original,
      task~,
    ) {
    Err(issue) => return Err(InputLogical(issue))
    Ok(value) => value
  }
  Ok((identity, logical))
}

///|
fn issue_live_whole_file_source_evidence(
  acquisition : @rows.RowInputAcquisition,
  captured : @rows.RowSourceCapture,
  identity : @execution_query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  scope : String,
  completed : String,
) -> Result[@publication.RunEvidenceValue, NativeClientSourceWorkIssue] {
  let facts = @rows.row_input_acquisition_facts(acquisition)
  @rows.issue_row_input_source_evidence(
    acquisition,
    captured,
    identity,
    logical,
    scope,
    facts.source_data_policy_cid,
    completed,
  ).map_err(issue => SourceEvidence(issue))
}

///|
// Exact complete-input originals for EVERY capture, never Query substitutes.
// One synchronous identity scan is retained before each fallible advance;
// already-completed evidence coexists in the same quoted metadata frontier.
fn NativeClientRelationFileWork::prepare_managed_whole_source_evidence(
  self : NativeClientRelationFileWork,
  owner : @local.ClientInstalledManagedRun,
  slots : Array[Int32],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  result_controls : Int64,
  model_source_bindings~ : Int32,
) -> Result[NativeRelationFileWholeEvidence, NativeClientSourceWorkIssue] {
  let count = slots.length()
  guard self.run is Some(run) &&
    slots.get(0) is Some(first_slot) &&
    count <= 1073741822 &&
    model_source_bindings >= 0 &&
    self.capture_times is Some((started, completed)) &&
    self.identity_scan is None &&
    @local.installed_managed_capture_plan(
      owner,
      self.prepared,
      self.start.request(),
    )
    is Ok(plan) &&
    managed_relation_file_originals_match(
      self.access.source,
      self.prepared,
      self.start.request(),
    ) else {
    return Err(Configuration)
  }
  let source_count = count.to_int64()
  let member_count = model_source_bindings.to_int64()
  let model_source_binding = member_count > 0L
  // Base evidence retains two artifacts per Source. Model binding additionally
  // emits four order-only wires per Source and parses one fixed empty order.
  // Include all of them without depending on reclamation between validators.
  let copies = (if model_source_binding { 6L } else { 2L }) * source_count +
    (if model_source_binding { 4L } else { 3L })
  guard copies <= 2147483647L else { return Err(Configuration) }
  let binding : @execution.PreparationRepresentationUnits = if model_source_binding {
    let graph = @host.prepared_client_graph(self.prepared)
    let program = @strategy.graph_program(graph)
    let checks = @checked.source_execution_count(program).to_int64()
    let tasks = @strategy.graph_task_count(graph).to_int64()
    // A direct-occurrence inventory and one recheck per tuple each build
    // coordinate/check arrays. Per check allow selector result frames and
    // stage/task projections; port/ancestry checks borrow the checked graph.
    guard @execution.checked_preparation_add_product(
        0L, source_count, source_count,
      )
      is Some(port_pairs) &&
      @execution.checked_preparation_add_product(
        1L,
        source_count + port_pairs + 1L,
        checks + tasks + 1L,
      )
      is Some(visits) &&
      @execution.checked_preparation_add_product(0L, member_count, visits)
      is Some(all_visits) &&
      @execution.checked_preparation_add_product(0L, all_visits, 16L)
      is Some(headers) &&
      @execution.checked_preparation_add_product(0L, headers, 2L) is Some(slots) else {
      return Err(Configuration)
    }
    {
      record_headers: headers,
      reference_slots: slots,
      scalar_words: slots,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }
  } else {
    {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }
  }
  // Proofs and port vectors stay alongside the first validated observation.
  // Only that first admission builds the canonical Source observation bodies.
  let members = if model_source_binding {
    guard @execution.preparation_array_representation(1L, member_count, true)
      is Some(value) else {
      return Err(Configuration)
    }
    value
  } else {
    binding
  }
  guard @host.client_source_receipt_inventory_controls(source_count)
    is Some(receipts) &&
    @execution.compose_preparation_representation([
      binding,
      members,
      receipts,
      {
        // Per Source, same-original Stage requests Some H1/R1/W1 plus
        // graph_stage_operation_task H8/R4/W10: unit get/map Some+closure,
        // Step tag, Stage-task and task gets, owner get and returned Some.
        // Sum H9/R5/W11 = 272 logical bytes per original, before allocation;
        // no cursor/metadata phase or GC reuse supplies these products.
        // Retain the evidence and its Result beside the capture arrays. A
        // Model Work also holds one Some with the exact funded writer bounds.
        record_headers: 15L +
        9L * source_count +
        (if model_source_binding { 2L + source_count } else { 0L }),
        reference_slots: 35L +
        5L * source_count +
        (if model_source_binding { 1L + 3L * source_count } else { 0L }),
        scalar_words: 20L +
        11L * source_count +
        (if model_source_binding { 1L + source_count } else { 0L }),
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
    ])
    is Some(inventory) &&
    @execution.preparation_representation_cost(inventory) is Some(controls) &&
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
  let ledger = @strategy.captured_dag_ledger(run)
  let first = (self.source.capture)(first_slot).bind(original => {
    original.original_input(ledger)
  })
  let first_input = match first {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let (policy, scope) = match
    self.begin_file_identity_publication(first_input, metadata) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let receipts : Map[Int32, @host.ClientInferSourceReceipt] = Map([])
  let mut restored_metadata = 0L
  let restore_evidence = (wire : String) => {
    let mut refusal = FileWorkSourceBinding
    let value = @host.restore_client_invocation_source_evidence(
      wire,
      max_wire_bytes,
      max_nodes,
      64,
      extra => {
        guard @execution.checked_preparation_add_product(
            restored_metadata, extra, 1L,
          )
          is Some(next) else {
          return false
        }
        match self.reserve_source_growth(extra) {
          Err(issue) => {
            refusal = issue
            false
          }
          Ok(_) => {
            restored_metadata = next
            true
          }
        }
      },
    )
    match value {
      Some(evidence) => Ok(evidence)
      None => Err(refusal)
    }
  }
  for index in slots {
    if receipts.contains(index) {
      return Err(FileWorkSourceBinding)
    }
    match self.require_current() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let opened = match (self.source.capture)(index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let input = match opened.original_input(ledger) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if self.source_receipts.get(index) is Some(proof) {
      guard physical_equal(input, proof.source) else {
        return Err(FileWorkSourceBinding)
      }
      receipts[index] = proof
      continue
    }
    // A fresh capture obtains its proof only through the Source receipt ACK.
    // Cold reopening may reconstruct the proof from its authenticated body.
    guard opened is RestoredCapture(_, snapshot) else {
      return Err(FileWorkSourceBinding)
    }
    guard @local.prepared_installed_managed_whole_source_capacity(plan, index)
      is Some(capacity) else {
      guard model_source_binding &&
        snapshot is QueryModelFileSnapshot(saved, requirement, capacity, _) &&
        @local.installed_managed_source_occurrence(
          owner,
          self.prepared,
          self.start.request(),
          index,
        )
        is Ok((_, _, task)) &&
        self.access.source is ManagedRelationFiles(_, sources, _) &&
        sources.get(index) is Some(port) else {
        return Err(FileWorkSourceBinding)
      }
      let bounds = match port.input {
        ReadRows(row) => {
          guard @local.prepared_installed_managed_capture_acquisition(
              plan, index,
            )
            is Some(acquisition) &&
            physical_equal(acquisition, row.acquisition) &&
            physical_equal(
              requirement,
              @rows.row_acquisition_requirement(acquisition),
            ) else {
            return Err(FileWorkSourceBinding)
          }
          query_file_row_evidence_limits(input, acquisition)
        }
        RestoredQuery(original) => {
          guard physical_equal(original, capacity) &&
            @local.prepared_installed_restored_query_matches(
              plan, index, original,
            ) else {
            return Err(FileWorkSourceBinding)
          }
          @local.client_saved_query_source_export_limits(input, requirement)
        }
        BorrowInput(_) | SupplyRows(_) => return Err(FileWorkSourceBinding)
      }
      guard bounds is Ok(bounds) else { return Err(FileWorkSourceBinding) }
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
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @host.issue_captured_source_input_logical(
          @strategy.captured_dag_graph(run),
          input,
          identity,
          requirement,
          task~,
        )
        is Ok(logical) &&
        @publication.run_evidence_value_json(logical) == saved.logical else {
        return Err(FileWorkSourceBinding)
      }
      let evidence = match restore_evidence(saved.evidence) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let proof : @host.ClientInferSourceReceipt = {
        source: input, identity, original: @host.Query(requirement), logical, evidence,
      }
      match self.retain_file_source_receipt_geometry(proof) {
        Ok(_) => self.source_receipts[index] = proof
        Err(issue) => return Err(issue)
      }
      receipts[index] = proof
      continue
    }
    guard snapshot is WholeModelFileSnapshot(_, selected, _) &&
      physical_equal(selected, capacity) else {
      return Err(FileWorkSourceBinding)
    }
    let acquisition = @local.installed_whole_source_acquisition(capacity)
    let original = @local.installed_whole_source_original(capacity)
    let task = match
      native_whole_source_publication_task(self.prepared, original) {
      None => return Err(InputLogical(@host.ForeignPrepared))
      Some(value) => value
    }
    let (identity, logical) = match
      self.whole_input_identity(
        input,
        metadata,
        acquisition,
        original,
        task,
        @local.installed_whole_source_dependency_body_limit(capacity),
        model_source_bindings~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let (source_evidence, input_logical, _, _) = snapshot.wires()
    // A recomputed logical binds the restored rows to the acknowledged proof.
    guard @publication.run_evidence_value_json(logical) == input_logical else {
      return Err(FileWorkSourceBinding)
    }
    let evidence = match restore_evidence(source_evidence) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let proof : @host.ClientInferSourceReceipt = {
      source: input, identity, original: @host.Whole(original), logical, evidence,
    }
    match self.retain_file_source_receipt_geometry(proof) {
      Ok(_) => self.source_receipts[index] = proof
      Err(issue) => return Err(issue)
    }
    receipts[index] = proof
  }
  Ok({ receipts, scope, policy, started, completed, })
}

///|
// The decoder and its funding use the same entered Read as the Run lookup.
fn NativeClientRelationFileWork::verify_file_source_receipts_in_original_read(
  self : Self,
  work : NativeClientMockModelWork,
  required : @set.Set[@strategy_view.SourceOccurrenceAddress],
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard physical_equal(work.capture, self.access.base.operation.receiver.capture) else {
    return Err(FileWorkSourceBinding)
  }
  let checked = self.access.base.with_run_lookup_in_original_read(run => {
    match run {
      Retained(record) =>
        Some(work.verify_original_source_receipts(record, required))
      _ => None
    }
  }, source=self.access.source)
  match checked {
    Ok(Some(Ok(_))) => Ok(())
    Ok(Some(Err(issue))) => Err(Journal(issue))
    Ok(None) => Err(NeedsOriginalReconciliation)
    Err(issue) => Err(OriginalOperation(issue))
  }
}

///|
// The scheduler has supplied this Task's inputs. Admit only its own checked
// Source closure, against the same durable receipt proof as settlement.
fn NativeClientRelationFileWork::bind_file_model_source_receipts(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  reads : NativeLocalModelReadOwnership,
  work : NativeClientMockModelWork,
  index : Int32,
  result_count : Int32,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard reads.graphs.get(index) is Some(graph) &&
    physical_equal(graph, work.graph) &&
    physical_equal(work.compiled, self.compiled) &&
    physical_equal(work.definition, self.definition) &&
    @host.client_infer_occurrence_source_receipts(graph.occurrence) is Ok(required) &&
    @host.client_infer_required_direct_source_slots(graph.occurrence) is Ok(slots)
    else {
    return Err(FileWorkSourceBinding)
  }
  match self.verify_file_source_receipts_in_original_read(work, required) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if required.is_empty() {
    return if reads.retain_file_model_sources(index, None) {
      Ok(())
    } else {
      Err(FileWorkSourceBinding)
    }
  }
  guard !slots.is_empty() &&
    relation_file_result_publication_control_bytes(result_count)
    is Some(result_controls) else {
    return Err(FileWorkSourceBinding)
  }
  let evidence = match self.prepare_managed_whole_source_evidence(
    managed, slots, 65536, 8192, result_controls,
    model_source_bindings=reads.graphs.length(),
  ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (keyed, completed_at) = match self.keyed_lookup {
    Some(lookup) =>
      match self.access.source.managed_keyed_source() {
        Some(plan) if @host.client_infer_occurrence_matches_keyed_source(
            graph.occurrence, plan.acquisition,
          ) => {
          guard @host.client_keyed_lookup_native_completion(lookup)
            is Some(completion) &&
            @publication.model_lookup_receipt_interval(completion.receipt)
            is Some((_, completed)) &&
            @host.issue_client_keyed_lookup_observation(lookup, evidence.scope, completed)
            is Ok(observed) else {
            return Err(FileWorkSourceBinding)
          }
          (Some(observed), if completed >= evidence.completed { completed } else { evidence.completed })
        }
        _ => (None, evidence.completed)
      }
    None => (None, evidence.completed)
  }
  if keyed is None && reads.whole_inputs is Some(held) {
    for earlier in 0..<index {
      guard held.sources.get(earlier) is Some(PreparedFileModelSources(Some(previous))) &&
        @host.borrow_client_infer_inherited_source_scope(
          previous, graph.occurrence, evidence.receipts,
        ) is Some(scope) else {
        continue
      }
      return self.require_current().bind(_ => {
        if reads.retain_file_model_sources(index, Some(scope)) {
          Ok(())
        } else {
          Err(FileWorkSourceBinding)
        }
      })
    }
  }
  guard @host.admit_client_infer_source_receipts(
    graph.occurrence, evidence.receipts, evidence.scope, evidence.started, completed_at, keyed~,
  ) is Ok(original) else {
    return Err(FileWorkSourceBinding)
  }
  self.require_current().bind(_ => {
    if reads.retain_file_model_sources(index, Some(original)) {
      Ok(())
    } else {
      Err(FileWorkSourceBinding)
    }
  })
}

///|
// Terminal Source evidence is the Run's complete acknowledged inventory.
// A Model need not have read every Source that the executed Result uses.
fn NativeClientRelationFileWork::completed_model_observation_sources(
  self : Self,
  leader : NativeClientMockModelWork,
) -> Result[Array[@publication.ModelSourceObservation], NativeClientSourceWorkIssue] {
  guard self.execution is Some(_) &&
    self.run is Some(run) &&
    self.whole_evidence is Some(evidence) &&
    physical_equal(self.compiled, leader.compiled) &&
    physical_equal(self.definition, leader.definition) else {
    return Err(FileWorkSourceBinding)
  }
  let graph = @strategy.captured_dag_graph(run)
  let required = @set.Set(graph.source_occurrence_addresses().collect())
  match self.verify_file_source_receipts_in_original_read(leader, required) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let sources : Array[@publication.ModelSourceObservation] = Array(capacity=required.length())
  for slot in 0..<evidence.receipts.length() {
    guard evidence.receipts.get(slot) is Some(receipt) &&
      @host.admit_client_run_source_receipt_observation(
        receipt, evidence.scope, evidence.started, evidence.completed,
      ) is Ok(original) else {
      return Err(FileWorkSourceBinding)
    }
    sources.push(original)
  }
  if self.keyed_lookup is Some(lookup) {
    guard @host.client_keyed_lookup_native_completion(lookup)
      is Some(completion) &&
      @publication.model_lookup_receipt_interval(completion.receipt)
      is Some((_, completed)) &&
      @host.issue_client_keyed_lookup_observation(lookup, evidence.scope, completed)
      is Ok(observed) &&
      @host.admit_client_keyed_source_observation(
        observed, evidence.scope, evidence.started, completed,
      ) is Ok(original) else {
      return Err(FileWorkSourceBinding)
    }
    sources.push(original)
  }
  if sources.length() != required.length() {
    return Err(FileWorkSourceBinding)
  }
  self.require_current().map(_ => sources)
}

///|
/// Bind the Model issuer only after its Source evidence is the exact ordered
/// inventory retained by this Work. The issuer owns all Model slot material.
pub fn NativeClientRelationFileWork::bind_model_publication(
  self : Self,
  leader : NativeClientMockModelWork,
) -> Result[Unit, NativeClientSourcePublicationIssue] {
  guard self.publication_original is None &&
    self.execution is Some(_) &&
    self.whole_evidence is Some(original) &&
    self.access.source.managed_file_owner() is Some(owner) &&
    leader.unbound_publication_issuer(
      self.start.request(),
      self.compiled,
      self.definition,
    )
    is Some(issued) else {
    return Err(SourceBindingMismatch)
  }
  match self.require_current() {
    Err(issue) => return Err(Work(issue))
    Ok(_) => ()
  }
  let captures = Array(capacity=original.receipts.length())
  let originals = Array(capacity=original.receipts.length())
  let logicals = Array(capacity=original.receipts.length())
  guard self.run is Some(run) &&
    original.receipts.length() == (self.source.count)() else {
    return Err(SourceBindingMismatch)
  }
  let ledger = @strategy.captured_dag_ledger(run)
  for index in 0..<original.receipts.length() {
    guard original.receipts.get(index) is Some(receipt) &&
      (self.source.capture)(index).bind(capture => {
        capture.original_input(ledger)
      })
      is Ok(input) &&
      physical_equal(input, receipt.source) else {
      return Err(SourceBindingMismatch)
    }
    captures.push(input)
    originals.push(receipt.evidence)
    logicals.push(receipt.logical)
  }
  if self.keyed_lookup is Some(lookup) {
    guard @host.client_keyed_lookup_native_completion(lookup) is Some(done) else {
      return Err(SourceBindingMismatch)
    }
    originals.push(done.source)
    logicals.push(done.input)
  }
  guard leader.observation_original() is Some((observation, invocation)) &&
    leader.bindable_publication_inputs(issued) is Some((inputs, _) as material) &&
    @infer.observation_issuance_source_originals(issued) is Some(sources) &&
    @infer.observation_issuance_source_interval(issued) is Some((started_at, completed_at)) &&
    started_at == original.started &&
    sources.length() == originals.length() else {
    return Err(SourceBindingMismatch)
  }
  for index, source in sources {
    let expected = originals[index]
    // The saved Model scope and File snapshot independently restore the
    // same authenticated evidence. Their object identities are process-local.
    let matches = if (self.source.capture)(index) is Ok(RestoredCapture(_)) {
      @publication.run_evidence_value_identity(source) ==
      @publication.run_evidence_value_identity(expected)
    } else {
      physical_equal(source, expected)
    }
    if !matches {
      return Err(SourceBindingMismatch)
    }
  }
  @local.bind_program_model_publication_invocation(
    owner,
    self.prepared,
    self.compiled,
    self.definition,
    run,
    observation,
    invocation,
    inputs,
    original.policy,
    source_inputs=Some({
      captures,
      evidence: sources,
      lookup: self.keyed_lookup,
      started_at,
      completed_at,
    }),
    terminal_content=self.model_content.bind(value => value.generation),
  )
  .map_err(issue => NativeClientSourcePublicationIssue::Work(Preparation(issue)))
  .bind(_ => {
    // Retain both edges before rechecking current for the caller. Error/close
    // retires the same aliases before returning the issuer's reservation.
    leader.publication_inputs = Some(material)
    self.publication_original = Some(
      (
        sources,
        logicals,
        observation,
        invocation,
        inputs,
        original.policy,
      ),
    )
    self.require_current().map_err(issue => Work(issue))
  })
}

///|
/// End the File Work's publication aliases after Store retirement, before the
/// original Model Work settles the publication reservation.
pub fn NativeClientRelationFileWork::retire_model_publication(
  self : Self,
) -> Bool {
  guard @host.client_compiled_run_has_infers(self.compiled) &&
    self.publication_original is Some((_, _, _, invocation, _, _)) else {
    return true
  }
  self.close_export()
  guard self.output_bridges is None &&
    self.access.source.managed_file_owner() is Some(owner) &&
    @local.retire_program_model_publication_invocation(owner, invocation) else {
    return false
  }
  self.publication = None
  self.publication_original = None
  true
}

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
  captures : Array[@rows.RowSourceCapture]
  originals : Array[@host.ClientInferSourceOriginal]
  identities : Array[@execution_query.CapturedSourceRelationIdentity]
  evidences : Array[@publication.RunEvidenceValue]
  logicals : Array[@publication.RunEvidenceValue]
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
// Exact complete-input originals for EVERY capture, never Query substitutes.
// One synchronous identity scan is retained before each fallible advance;
// already-completed evidence coexists in the same quoted metadata frontier.
fn NativeClientRelationFileWork::prepare_managed_whole_source_evidence(
  self : NativeClientRelationFileWork,
  owner : @local.ClientInstalledManagedRun,
  source_count : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  result_controls : Int64,
  model_source_bindings~ : Int32,
) -> Result[NativeRelationFileWholeEvidence, NativeClientSourceWorkIssue] {
  let count = match self.source {
    Managed(captured_count, _, _) => captured_count()
    RestoredWhole(captures, _) => captures.length()
  }
  guard count > 0 &&
    count == source_count &&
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
  guard @execution.compose_preparation_representation([
      binding,
      members,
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
  let first = match self.source {
    Managed(_, capture, _) if self.run is Some(run) =>
      capture(0).bind(original => {
        original.original_input(@strategy.captured_dag_ledger(run))
      })
    _ => self.whole_file_evidence_input(0).map(value => value.0)
  }
  let first_input = match first {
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
  let evidences = []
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
  let logicals = []
  let originals = []
  for index in 0..<count {
    match self.require_current() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    guard @local.prepared_installed_managed_whole_source_capacity(plan, index)
      is Some(capacity) else {
      guard model_source_binding &&
        self.run is Some(run) &&
        @local.installed_managed_source_occurrence(
          owner,
          self.prepared,
          self.start.request(),
          index,
        )
        is Ok((_, _, task)) &&
        @local.installed_managed_publication_limits(
          owner,
          self.prepared,
          max_wire_bytes,
        )
        is Some(limits) else {
        return Err(FileWorkSourceBinding)
      }
      let observed = match self.source {
        Managed(_, capture_at, _) =>
          capture_at(index).bind(capture => {
            capture
            .original_input(@strategy.captured_dag_ledger(run))
            .bind(input => {
              self.query_file_source_evidence(
                plan,
                run,
                index,
                task,
                capture,
                input,
                metadata,
                scope,
                completed,
                limits,
                model_source_bindings~,
              )
            })
          })
        RestoredWhole(restored, snapshots) => {
          guard restored
            .get(index)
            .bind(@local.accounted_client_source_capture_source)
            is Some(input) &&
            snapshots.get(index)
            is Some(QueryModelFileSnapshot(snapshot, requirement, capacity)) &&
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
          self
          .scan_file_identity(
            input,
            metadata,
            bounds.max_rows,
            bounds.values,
            bounds.payload_wire,
            bounds.logical_wire,
            bounds.schema,
            bounds.max_batch_bytes,
            model_source_bindings~,
          )
          .bind(identity => {
            let original = @host.issue_captured_source_input_logical(
              @strategy.captured_dag_graph(run),
              input,
              identity,
              requirement,
              task~,
            )
            guard original is Ok(logical) &&
              @publication.run_evidence_value_json(logical) == snapshot.logical else {
              return Err(FileWorkSourceBinding)
            }
            let evidence = match restore_evidence(snapshot.evidence) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            Ok((identity, requirement, logical, evidence))
          })
        }
      }
      match observed {
        Err(issue) => return Err(issue)
        Ok((identity, requirement, logical, evidence)) => {
          identities.push(identity)
          logicals.push(logical)
          evidences.push(evidence)
          originals.push(@host.Query(requirement))
        }
      }
      continue
    }
    let (input, captured) = match self.whole_file_evidence_input(index) {
      Err(issue) => return Err(issue)
      Ok(value) => value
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
    let evidence = match (captured, self.source) {
      (Some(captured), _) => {
        let facts = @rows.row_input_acquisition_facts(acquisition)
        let original = match
          @rows.issue_row_input_source_evidence(
            acquisition,
            captured,
            identity,
            logical,
            scope,
            facts.source_data_policy_cid,
            completed,
          ) {
          Err(issue) => return Err(SourceEvidence(issue))
          Ok(value) => value
        }
        captures.push(captured)
        original
      }
      (None, RestoredWhole(_, snapshots)) => {
        let (source_evidence, input_logical, _, _) = snapshots[index].wires()
        // The approved original already attests this physical receipt. A
        // recomputed logical binds the restored rows to that same receipt.
        guard @publication.run_evidence_value_json(logical) == input_logical else {
          return Err(FileWorkSourceBinding)
        }
        match restore_evidence(source_evidence) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      }
      _ => return Err(FileWorkSourceBinding)
    }
    if model_source_binding {
      originals.push(@host.Whole(original))
    }
    identities.push(identity)
    evidences.push(evidence)
    logicals.push(logical)
  }
  Ok({
    captures,
    originals,
    identities,
    evidences,
    logicals,
    scope,
    policy,
    started,
    completed,
  })
}

///|
// Borrow the same ordered captures that entered the configured DAG. Common
// binds them to the original Model occurrence and rejects equal foreign data.
fn NativeClientRelationFileWork::admit_managed_whole_model_sources(
  self : Self,
  graphs : Array[@host.ClientInferPlanGraph],
  captures : Array[@execution_query.CapturedInputSource],
  evidence : NativeRelationFileWholeEvidence,
) -> Result[
  Array[@host.ClientInferComposedSources],
  NativeClientSourceWorkIssue,
] {
  guard graphs.get(0) is Some(first) &&
    self.whole_evidence is Some(original) &&
    physical_equal(original, evidence) &&
    self.execution is None else {
    return Err(FileWorkSourceBinding)
  }
  let (keyed, completed_at) = match self.keyed_lookup {
    None => (None, evidence.completed)
    Some(lookup) => {
      guard @host.client_keyed_lookup_native_completion(lookup)
        is Some(completion) &&
        @publication.model_lookup_receipt_interval(completion.receipt)
        is Some((_, completed)) &&
        @host.issue_client_keyed_lookup_observation(
          lookup,
          evidence.scope,
          completed,
        )
        is Ok(observed) else {
        return Err(FileWorkSourceBinding)
      }
      (Some(observed), completed)
    }
  }
  let original = match
    @host.admit_client_infer_composed_sources_owned(
      first.occurrence,
      captures,
      evidence.identities,
      evidence.originals,
      evidence.logicals,
      evidence.evidences,
      evidence.scope,
      evidence.started,
      completed_at,
      keyed~,
    ) {
    Ok(value) => value
    Err(_) => return Err(FileWorkSourceBinding)
  }
  guard self.run is Some(run) &&
    self.access.source.managed_file_owner() is Some(owner) &&
    @local.installed_managed_capture_plan(
      owner,
      self.prepared,
      self.start.request(),
    )
    is Ok(plan) else {
    return Err(FileWorkSourceBinding)
  }
  match self.source {
    Managed(_, capture_at, _) => {
      // A later Task can still owe its input port. The Model uses the
      // original retained receipt only as Source evidence, not as a port.
      let ledger = @strategy.captured_dag_ledger(run)
      for index, source in captures {
        guard capture_at(index).bind(value => value.original_input(ledger))
          is Ok(original) &&
          physical_equal(original, source) else {
          return Err(FileWorkSourceBinding)
        }
      }
    }
    RestoredWhole(_) =>
      if !@local.installed_source_captures_match_model_run(plan, run, captures) {
        return Err(FileWorkSourceBinding)
      }
  }
  let bindings : Array[@host.ClientInferComposedSources] = Array(
    capacity=graphs.length(),
  )
  bindings.push(original)
  for index in 1..<graphs.length() {
    match
      @host.bind_client_infer_composed_sibling(
        original,
        graphs[index].occurrence,
      ) {
      Ok(value) => bindings.push(value)
      Err(_) => return Err(FileWorkSourceBinding)
    }
  }
  self.require_current().map(_ => bindings)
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
  let originals = original.evidences
  let (expected_sources, expected_logicals, completed_at) = match
    self.keyed_lookup {
    None => (originals, original.logicals, original.completed)
    Some(lookup) => {
      guard @host.client_keyed_lookup_native_completion(lookup) is Some(done) &&
        @publication.model_lookup_receipt_interval(done.receipt)
        is Some((_, completed)) else {
        return Err(SourceBindingMismatch)
      }
      let sources = originals.copy()
      sources.push(done.source)
      let logicals = original.logicals.copy()
      logicals.push(done.input)
      (sources, logicals, completed)
    }
  }
  guard leader.observation_original() is Some((observation, invocation)) &&
    leader.bindable_publication_inputs(issued) is Some((inputs, _) as material) &&
    @infer.observation_issuance_source_originals(issued) is Some(sources) &&
    sources.length() == expected_sources.length() else {
    return Err(SourceBindingMismatch)
  }
  let restored = self.source is RestoredWhole(_)
  for index, source in sources {
    let expected = expected_sources[index]
    // The saved Model scope and File snapshot independently restore the
    // same authenticated evidence. Their object identities are process-local.
    let matches = if restored {
      @publication.run_evidence_value_identity(source) ==
      @publication.run_evidence_value_identity(expected)
    } else {
      physical_equal(source, expected)
    }
    if !matches {
      return Err(SourceBindingMismatch)
    }
  }
  guard self.run is Some(run) else { return Err(SourceBindingMismatch) }
  let captures = Array(capacity=original.evidences.length())
  for index in 0..<original.evidences.length() {
    let captured = match self.source {
      RestoredWhole(restored, _) =>
        restored.get(index).bind(@local.accounted_client_source_capture_source)
      Managed(_, capture_at, _) =>
        capture_at(index)
        .to_option()
        .bind(capture => {
          capture.original_input(@strategy.captured_dag_ledger(run)).to_option()
        })
    }
    guard captured is Some(input) else { return Err(SourceBindingMismatch) }
    captures.push(input)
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
      started_at: original.started,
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
        expected_logicals,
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

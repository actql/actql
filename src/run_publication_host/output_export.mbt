///|
/// Limits shared by every environment that exports a completed Relation for
/// formal publication. Keeping the complete limit set portable prevents an
/// adapter from silently weakening identity or schema admission.
pub(all) struct PublicationOutputExportLimits {
  max_result_fields : Int32
  max_result_mapping_work : Int32
  max_result_order_work : Int32
  max_result_workspace_entries : Int32
  max_rows : Int32
  values : @execution.ValueLimits
  payload_wire : @execution.RowWireLimits
  logical_wire : @execution.RowWireLimits
  schema : @execution.RelationSchemaIdentityLimits
  max_batch_bytes : Int32
}

///|
/// Portable failures for the completed-output publication boundary.
pub(all) enum PublicationOutputExportIssue {
  InvalidState
  UnknownResult
  Retain(@strategy.RunIssue)
  Output(@execution.CompletedExportIssue)
  Evidence(@publication.ResultEvidenceIssuanceIssue)
  Artifact(@publication.ResultArtifactIssuanceIssue)
  DurableBinding(@publication.DurableResultBindingIssue)
  Capture(@publication.CapturedRunIssuanceIssue)
  Source(@query.CapturedSourceIssue)
}

///|
/// Opaque state for one bounded export. Environment adapters may persist the
/// emitted chunks, but all value interpretation and evidence issuance stays
/// in this portable owner.
enum PublicationResultRetention {
  Cells(@strategy.CapturedResultBorrow)
  Any(@strategy.CapturedAnyResultBorrow)
  EffectResult(
    @strategy.CapturedAnyResultBorrow,
    @execution.ManagedResultOccurrence,
  )
}

///|
struct PublicationOutputExport {
  stream : @execution.CompletedOutputExport
  mut retained : PublicationResultRetention?
  replay_values : @execution.ValueLimits
  replay_wire : @execution.RowWireLimits
  max_batch_bytes : Int32
  max_snapshot_workspace : Int32
  definition : @publication.PublicationContract?
  declared_fields : Array[String]?
  mut receipt : @execution.CompletedRelationExportReceipt?
  mut evidence : @publication.ResultOrderingEvidence?
  mut artifact : @publication.PublicationContract?
}

///|
/// This export must still own the exact Run's retained Result occurrence.
/// Standalone exports and released pins cannot acquire captured Run custody.
pub fn PublicationOutputExport::matches_captured_run(
  self : PublicationOutputExport,
  run : @strategy.CapturedDAG,
) -> Bool {
  match self.retained {
    Some(Cells(borrow)) =>
      @strategy.captured_result_borrow_matches_run(borrow, run)
    Some(Any(borrow)) =>
      @strategy.captured_any_result_borrow_matches_run(borrow, run)
    Some(EffectResult(borrow, _)) =>
      self.receipt is Some(_) &&
      @strategy.captured_any_result_borrow_matches_run(borrow, run)
    None => false
  }
}

///|
/// Use the sealed Result already retained by this Effect input set. The
/// public occurrence must be the same checked port. The dependency owner
/// remains responsible for its pin and receipt.
pub fn borrow_captured_effect_result_publication_export(
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  result : Int32,
  exported : @strategy.CapturedEffectLocalResultExport,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  limits : PublicationOutputExportLimits,
  producer~ : ClientEffectLocalResultArtifact? = None,
) -> Result[PublicationOutputExport, PublicationOutputExportIssue] {
  let run = @strategy.captured_effect_run_dag(captured)
  let (task, occurrence, definition) = match
    captured_result_publication_binding(run, result) {
    Ok(value) => value
    Err(_) => return Err(UnknownResult)
  }
  let selected = @strategy.captured_effect_local_result_export_result(exported)
  let borrow = @strategy.captured_effect_local_result_borrow(selected)
  let original = @strategy.captured_any_result_borrow_occurrence(borrow)
  // Local dependency discovery binds its own occurrence handle to the same
  // checked port. Compare the real task, owner and port across those views.
  if !@strategy.captured_effect_inputs_match_run(inputs, captured) ||
    task != @strategy.captured_effect_local_result_task(selected) ||
    !physical_equal(
      @execution.managed_result_occurrence_owner(occurrence),
      @execution.managed_result_occurrence_owner(original),
    ) ||
    !physical_equal(
      @execution.managed_result_occurrence_port(occurrence),
      @execution.managed_result_occurrence_port(original),
    ) ||
    !publication_export_receipt_matches(
      inputs, exported, receipt, borrow, result, producer,
    ) {
    return Err(Output(ForeignMaterial))
  }
  let (bytes, nodes, rows, depth) = match
    @execution.completed_relation_export_snapshot_extent(stream, receipt) {
    Ok(value) => value
    Err(issue) => return Err(Output(issue))
  }
  guard captured_result_publication_row_ceiling(
      @strategy.captured_dag_graph(run),
      result,
      occurrence,
    )
    is Ok(ceiling) else {
    return Err(Output(Admission(CaptureLimit)))
  }
  let (_, payload_bytes, payload_nodes, payload_depth, fields) = @execution.completed_relation_export_scalar_geometry(
    receipt,
  )
  let usage = @execution.output_stream_value_usage(
    @execution.completed_relation_export_content(receipt),
  )
  if rows > limits.max_rows ||
    (ceiling is Some(maximum) && rows.to_int64() > maximum) ||
    bytes > limits.logical_wire.max_bytes ||
    nodes > limits.logical_wire.max_nodes ||
    depth > limits.logical_wire.max_depth ||
    payload_bytes > limits.payload_wire.max_bytes ||
    payload_nodes > limits.payload_wire.max_nodes ||
    payload_depth > limits.payload_wire.max_depth ||
    fields > limits.max_result_fields ||
    fields > limits.payload_wire.max_columns ||
    usage.nodes > limits.values.max_nodes ||
    usage.text_bytes > limits.values.max_text_bytes ||
    usage.work > limits.values.max_work {
    return Err(Output(Admission(CaptureLimit)))
  }
  Ok({
    stream,
    retained: Some(EffectResult(borrow, occurrence)),
    replay_values: limits.values,
    replay_wire: limits.payload_wire,
    max_batch_bytes: limits.max_batch_bytes,
    max_snapshot_workspace: limits.max_result_workspace_entries,
    definition: Some(definition),
    declared_fields: Some(
      @results.fields(
        @results.port_result(
          @execution.managed_result_occurrence_port(occurrence),
        ),
      ),
    ),
    receipt: Some(receipt),
    evidence: None,
    artifact: None,
  })
}

///|
// A preconsumer Unit owns its original export through publication. The
// final inputs identify the Run but cannot substitute their own receipt.
// Receipt validation may call the installed material. Recheck the live
// Run and retention after that call without querying availability again.
fn publication_export_receipt_matches(
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
  borrow : @strategy.CapturedAnyResultBorrow,
  result : Int32,
  producer : ClientEffectLocalResultArtifact?,
) -> Bool {
  match producer {
    None =>
      @strategy.captured_effect_local_result_export_matches_receipt(
        inputs, exported, receipt,
      )
    Some(artifact) =>
      artifact.custody is AcquiredUnit(unit) &&
      artifact.source is ResultSource(original, _) &&
      physical_equal(original, borrow) &&
      physical_equal(artifact.export_receipt, receipt) &&
      client_effect_local_result_artifact_matches_public_result(
        artifact.invocation.owner,
        inputs,
        artifact,
        result,
      ) &&
      @strategy.captured_effect_local_unit_result_export_matches_receipt(
        unit, exported, receipt,
      ) &&
      @strategy.captured_effect_local_unit_inputs_match_inputs(unit, inputs) &&
      @strategy.captured_effect_local_unit_result_export_retained(
        unit, exported,
      )
  }
}

///|
fn PublicationOutputExport::retained_effect_result_available(
  self : Self,
) -> Bool {
  match self.retained {
    Some(EffectResult(borrow, _)) =>
      @strategy.captured_any_result_borrow_available(borrow)
    _ => true
  }
}

///|
/// Bounded second traversal of the already identified immutable Result view.
/// It exists so a Store can receive bytes only after the exact semantic and
/// publication bindings are known.
priv enum PublicationOutputReplayOrigin {
  Completed(
    @execution.CompletedOutputExport,
    (String, Int32, Int32, Int32),
    Int32,
  )
  Captured(@publication.CapturedSnapshotPayload)
}

///|
struct PublicationOutputReplay {
  origin : PublicationOutputReplayOrigin
  mut captured_ended : Bool
  mut finished : Bool
}

///|
pub fn prepare_publication_output_export(
  output : @execution.CompletedOutput,
  limits : PublicationOutputExportLimits,
) -> Result[PublicationOutputExport, PublicationOutputExportIssue] {
  @execution.prepare_completed_relation_export(
    output,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  )
  .map(stream => {
    stream,
    retained: None,
    replay_values: limits.values,
    replay_wire: limits.payload_wire,
    max_batch_bytes: limits.max_batch_bytes,
    max_snapshot_workspace: limits.max_result_workspace_entries,
    definition: None,
    declared_fields: None,
    receipt: None,
    evidence: None,
    artifact: None,
  })
  .map_err(issue => Output(issue))
}

///|
/// Export the exact completed acquisition task before its dependent Compute.
/// This is an internal task port, not another Named Result or Run. The existing
/// capture Owner retains its physical bytes and the caller retains the Run
/// until the export and every downstream borrow are finished.
pub fn prepare_acquired_task_publication_export(
  run : @strategy.CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
  limits : PublicationOutputExportLimits,
) -> Result[PublicationOutputExport, PublicationOutputExportIssue] {
  if !@strategy.captured_task_source_matches(run, task, source) {
    return Err(Output(ForeignMaterial))
  }
  @query.prepare_captured_source_relation_export(
    source,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  )
  .map(stream => {
    stream,
    retained: None,
    replay_values: limits.values,
    replay_wire: limits.payload_wire,
    max_batch_bytes: limits.max_batch_bytes,
    max_snapshot_workspace: limits.max_result_workspace_entries,
    definition: None,
    declared_fields: None,
    receipt: None,
    evidence: None,
    artifact: None,
  })
  .map_err(issue => Source(issue))
}

///|
/// Prepare an exact checked Result occurrence after a retained managed
/// Relation has been re-admitted as a completed output. The caller supplies
/// the definition and occurrence obtained from the same captured graph.
pub fn prepare_result_publication_export(
  output : @execution.CompletedOutput,
  occurrence : @execution.ManagedResultOccurrence,
  definition : @publication.PublicationContract,
  limits : PublicationOutputExportLimits,
) -> Result[PublicationOutputExport, PublicationOutputExportIssue] {
  @execution.prepare_completed_result_relation_export(
    output,
    occurrence,
    {
      max_fields: limits.max_result_fields,
      max_mapping_work: limits.max_result_mapping_work,
      max_order_work: limits.max_result_order_work,
      max_workspace_entries: limits.max_result_workspace_entries,
    },
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  )
  .map(stream => {
    stream,
    retained: None,
    replay_values: limits.values,
    replay_wire: limits.payload_wire,
    max_batch_bytes: limits.max_batch_bytes,
    max_snapshot_workspace: limits.max_result_workspace_entries,
    definition: Some(definition),
    declared_fields: Some(
      @results.fields(
        @results.port_result(
          @execution.managed_result_occurrence_port(occurrence),
        ),
      ),
    ),
    receipt: None,
    evidence: None,
    artifact: None,
  })
  .map_err(issue => Output(issue))
}

///|
/// Read the effective row restriction from this exact checked Unit Result.
/// A physical output envelope is allocation policy, not permission to exceed
/// the Host/Program publication limit retained by the checked occurrence.
fn captured_result_publication_row_ceiling(
  graph : @strategy.CheckedDAG,
  result : Int32,
  occurrence : @execution.ManagedResultOccurrence,
) -> Result[Int64?, Unit] {
  guard @strategy.graph_result_task(graph, result) is Some(task) &&
    @strategy.graph_task_unit_index(graph, task) is Some(unit) &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(
      @execution.managed_result_occurrence_owner(occurrence),
      owner,
    ) else {
    return Err(())
  }
  let program = @strategy.graph_program(graph)
  guard @checked.unit_publication_count(program, unit) is Some(count) else {
    return Err(())
  }
  let port = @execution.managed_result_occurrence_port(occurrence)
  let mut selected_limit = None
  for index in 0..<count {
    let publication = @checked.unit_publication_at(program, unit, index).unwrap()
    let selected = @checked.publication_selection(publication)
    let resolution = @context.publication_row_limit_result(selected)
    if resolution.stage == unit && physical_equal(resolution.port, port) {
      if selected_limit is Some(_) {
        return Err(())
      }
      selected_limit = Some(selected)
    }
  }
  match selected_limit {
    Some(selected) => Ok(@context.publication_row_limit_maximum(selected))
    None => Err(())
  }
}

///|
/// Prepare the exact checked Named Result occurrence from a captured Run.
/// Result lookup, projection, and ordering are fixed before any bytes escape.
pub fn prepare_captured_result_publication_export(
  run : @strategy.CapturedDAG,
  result : Int32,
  limits : PublicationOutputExportLimits,
  converted_output? : @execution.CompletedOutput,
  max_pins~ : Int32 = 0,
) -> Result[PublicationOutputExport, PublicationOutputExportIssue] {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_result_task(graph, result) is Some(task) else {
    return Err(UnknownResult)
  }
  guard @strategy.graph_result_occurrence(graph, result) is Some(occurrence) else {
    return Err(UnknownResult)
  }
  guard @strategy.graph_result_name(graph, result) is Some(result_name) else {
    return Err(UnknownResult)
  }
  guard captured_result_publication_row_ceiling(graph, result, occurrence)
    is Ok(row_ceiling) else {
    return Err(UnknownResult)
  }
  let definition = match
    @publication.prepare_result_definition(
      @strategy.graph_program_definition_cid(graph),
      result_name,
    ) {
    Ok(value) => @publication.result_definition_contract(value)
    Err(_) => return Err(UnknownResult)
  }
  // An export owns a separate checked consumer pin. Closing the ordinary
  // task port cannot revoke this Result while persistence is in progress.
  let ceiling = if max_pins == 0 {
    @strategy.graph_result_count(graph) + 1
  } else {
    max_pins
  }
  if task < @strategy.captured_compute_first_task(run) {
    // A captured Source is already complete and has no cell Compute target.
    // Keep its exact occurrence/owner and use the existing Source Result
    // projection; an equal-looking replacement cell output is not authority.
    if converted_output is Some(_) {
      return Err(Output(ForeignMaterial))
    }
    let borrow = match
      @strategy.borrow_captured_any_result_output(
        run, task, occurrence, ceiling,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Retain(issue))
    }
    guard @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) else {
      @strategy.release_captured_any_result_borrow(borrow) |> ignore
      return Err(Output(Unavailable))
    }
    if row_ceiling is Some(maximum) && rows.to_int64() > maximum {
      @strategy.release_captured_any_result_borrow(borrow) |> ignore
      return Err(Output(Admission(CaptureLimit)))
    }
    let preparation = match
      @strategy.start_captured_any_result_borrow_export(
        borrow,
        {
          max_fields: limits.max_result_fields,
          max_mapping_work: limits.max_result_mapping_work,
          max_order_work: limits.max_result_order_work,
          max_workspace_entries: limits.max_result_workspace_entries,
        },
        limits.max_rows,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        limits.max_batch_bytes,
      ) {
      Ok(value) => value
      Err(issue) => {
        @strategy.release_captured_any_result_borrow(borrow) |> ignore
        return Err(Output(issue))
      }
    }
    // Each advance is bounded and the existing Result owner accounts for
    // total rows, projection/order work, value nodes and retained bytes.
    while true {
      match
        @execution.advance_completed_result_relation_export(preparation, 256) {
        Ok((true, _)) => break
        Ok((false, _)) => continue
        Err(issue) => {
          @execution.cancel_completed_result_relation_export(preparation)
          |> ignore
          @strategy.release_captured_any_result_borrow(borrow) |> ignore
          return Err(Output(issue))
        }
      }
    }
    let stream = match
      @execution.finish_completed_result_relation_export_preparation(
        preparation,
      ) {
      Ok(value) => value
      Err(issue) => {
        @execution.cancel_completed_result_relation_export(preparation)
        |> ignore
        @strategy.release_captured_any_result_borrow(borrow) |> ignore
        return Err(Output(issue))
      }
    }
    return Ok({
      stream,
      retained: Some(Any(borrow)),
      replay_values: limits.values,
      replay_wire: limits.payload_wire,
      max_batch_bytes: limits.max_batch_bytes,
      max_snapshot_workspace: limits.max_result_workspace_entries,
      definition: Some(definition),
      declared_fields: Some(
        @results.fields(
          @results.port_result(
            @execution.managed_result_occurrence_port(occurrence),
          ),
        ),
      ),
      receipt: None,
      evidence: None,
      artifact: None,
    })
  }
  let borrow = match
    @strategy.borrow_captured_result_completion(run, task, occurrence, ceiling) {
    Ok(value) => value
    Err(issue) => return Err(Retain(issue))
  }
  let materialized = @strategy.captured_result_borrow_output(borrow)
  if row_ceiling is Some(maximum) &&
    @execution.completed_row_count(materialized).to_int64() > maximum {
    @strategy.release_captured_result_borrow(borrow) |> ignore
    return Err(Output(Admission(CaptureLimit)))
  }
  let selected = match converted_output {
    None => materialized
    Some(converted) => {
      if !@execution.completed_output_same_occurrence(materialized, converted) {
        @strategy.release_captured_result_borrow(borrow) |> ignore
        return Err(Output(ForeignMaterial))
      }
      converted
    }
  }
  match
    prepare_result_publication_export(
      selected,
      @strategy.captured_result_borrow_occurrence(borrow),
      definition,
      limits,
    ) {
    Ok(output_export) => {
      output_export.retained = Some(Cells(borrow))
      Ok(output_export)
    }
    Err(issue) => {
      @strategy.release_captured_result_borrow(borrow) |> ignore
      Err(issue)
    }
  }
}

///|
/// Prepare every declared Named Result in checked Program order. The caller
/// cannot omit a Result or substitute a name: the exact Result occurrences
/// come from the captured graph and each export remains bound to that graph.
pub fn prepare_all_captured_result_publication_exports(
  run : @strategy.CapturedDAG,
  limits : PublicationOutputExportLimits,
  converted_outputs? : Array[@execution.CompletedOutput?],
  max_pins~ : Int32 = 0,
) -> Result[Array[PublicationOutputExport], PublicationOutputExportIssue] {
  let graph = @strategy.captured_dag_graph(run)
  if converted_outputs is Some(values) &&
    values.length() != @strategy.graph_result_count(graph) {
    return Err(InvalidState)
  }
  let outputs : Array[PublicationOutputExport] = []
  for result in 0..<@strategy.graph_result_count(graph) {
    let converted = match converted_outputs {
      Some(values) => values[result]
      None => None
    }
    match
      prepare_captured_result_publication_export(
        run,
        result,
        limits,
        converted_output?=converted,
        max_pins~,
      ) {
      Ok(output) => outputs.push(output)
      Err(issue) => {
        for output in outputs {
          output.cancel()
        }
        return Err(issue)
      }
    }
  }
  Ok(outputs)
}

///|
/// Re-open the exact identified Result view for bounded durable persistence.
/// The replay is accepted only if its final physical receipt matches the first
/// traversal, while logical identity remains owned by that first traversal.
pub fn PublicationOutputExport::replay(
  self : PublicationOutputExport,
) -> Result[PublicationOutputReplay, PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  replay_completed_publication_relation(
    self.stream,
    receipt,
    self.replay_values,
    self.replay_wire,
    self.max_batch_bytes,
  )
}

///|
/// Use the same bounded replay for an already identified Result or Effect
/// source. The child verifies the original physical digest at finish.
pub fn replay_completed_publication_relation(
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  values : @execution.ValueLimits,
  wire : @execution.RowWireLimits,
  max_batch_bytes : Int32,
  content_references? : @execution.CompletedContentReferences,
) -> Result[PublicationOutputReplay, PublicationOutputExportIssue] {
  guard @execution.completed_output_export_workspace_slots(values, wire)
    is Some(workspace_slots) else {
    return Err(InvalidState)
  }
  let expected = @execution.output_stream_identity(
    @execution.completed_relation_export_content(receipt),
  )
  let replay = match content_references {
    None =>
      @execution.replay_completed_relation_export(
        stream, receipt, values, wire, max_batch_bytes,
      )
    Some(content) =>
      @execution.replay_completed_content_export(
        content, stream, receipt, values, wire, max_batch_bytes,
      )
  }
  replay
  .map(stream => {
    origin: Completed(stream, expected, workspace_slots),
    captured_ended: false,
    finished: false,
  })
  .map_err(issue => Output(issue))
}

///|
pub fn PublicationOutputReplay::next(
  self : PublicationOutputReplay,
  batch~ : Bool = false,
) -> Result[String?, PublicationOutputExportIssue] {
  if self.finished {
    return Err(InvalidState)
  }
  match self.origin {
    Completed(stream, _, _) =>
      @execution.next_completed_output_export(stream, batch~).map_err(issue => {
        Output(issue)
      })
    Captured(stream) => {
      if self.captured_ended {
        return Err(InvalidState)
      }
      let next = stream
        .next()
        .map_err(issue => PublicationOutputExportIssue::Capture(issue))
      if next is Ok(None) {
        self.captured_ended = true
      }
      next
    }
  }
}

///|
/// Step the same exact replay without exceeding the caller's grant. Consumed
/// work is reported even when the original cursor refuses the next row.
pub fn PublicationOutputReplay::advance(
  self : PublicationOutputReplay,
  quantum : Int32,
) -> (
  @execution.CompletedOutputExportAdvance?,
  Int32,
  PublicationOutputExportIssue?,
) {
  if self.finished {
    return (None, 0, Some(InvalidState))
  }
  match self.origin {
    Completed(stream, _, slots) =>
      advance_publication_output_stream(stream, quantum, slots, false)
    Captured(_) => (None, 0, Some(InvalidState))
  }
}

///|
/// Step the verified Native save replay under a work and row allowance.
pub fn PublicationOutputReplay::advance_whole_rows(
  self : PublicationOutputReplay,
  quantum : Int32,
  max_rows : Int32,
) -> (
  @execution.CompletedOutputExportAdvance?,
  Int32,
  Int32,
  PublicationOutputExportIssue?,
) {
  guard !self.finished && self.origin is Completed(stream, _, slots) else {
    return (None, 0, 0, Some(InvalidState))
  }
  advance_publication_output_whole_rows(stream, quantum, slots, max_rows, None)
}

///|
pub fn PublicationOutputReplay::rows_complete(
  self : PublicationOutputReplay,
) -> Result[Bool, PublicationOutputExportIssue] {
  if self.finished {
    return Err(InvalidState)
  }
  match self.origin {
    Completed(stream, _, _) =>
      @execution.completed_output_export_rows_complete(stream).map_err(issue => {
        Output(issue)
      })
    Captured(_) => Err(InvalidState)
  }
}

///|
pub fn prepare_captured_snapshot_payload_replay(
  snapshot : @publication.CapturedResultSnapshot,
  chunk_bytes : Int32,
) -> Result[PublicationOutputReplay, PublicationOutputExportIssue] {
  @publication.start_captured_result_snapshot_payload(snapshot, chunk_bytes)
  .map(stream => {
    origin: Captured(stream),
    captured_ended: false,
    finished: false,
  })
  .map_err(issue => Capture(issue))
}

///|
pub fn PublicationOutputReplay::finish(
  self : PublicationOutputReplay,
) -> Result[String, PublicationOutputExportIssue] {
  if self.finished {
    return Err(InvalidState)
  }
  let (stream, expected) = match self.origin {
    Completed(stream, expected, _) => (stream, expected)
    Captured(_) => {
      if !self.captured_ended {
        return Err(InvalidState)
      }
      self.finished = true
      return Ok("")
    }
  }
  match @execution.finish_completed_output_export(stream) {
    Ok((receipt, tail)) => {
      self.finished = true
      let actual = @execution.output_stream_identity(
        @execution.completed_export_content(receipt),
      )
      @execution.cancel_completed_export_receipt(receipt)
      if actual == expected {
        Ok(tail)
      } else {
        Err(Output(@execution.ForeignMaterial))
      }
    }
    Err(issue) => Err(Output(issue))
  }
}

///|
pub fn PublicationOutputReplay::cancel(self : PublicationOutputReplay) -> Unit {
  if !self.finished {
    match self.origin {
      Completed(stream, _, _) =>
        @execution.cancel_completed_output_export(stream)
      Captured(stream) => stream.cancel()
    }
    self.finished = true
  }
}

///|
pub fn PublicationOutputExport::next(
  self : PublicationOutputExport,
  batch~ : Bool = false,
) -> Result[String?, PublicationOutputExportIssue] {
  if self.receipt is Some(_) || self.retained is Some(EffectResult(_, _)) {
    return Err(InvalidState)
  }
  @execution.next_completed_output_export(self.stream, batch~).map_err(issue => {
    Output(issue)
  })
}

///|
/// Yield within a row using the original canonical export cursor. The driver
/// reserves this cursor's workspace before entry; this local ceiling is not a
/// substitute for that physical reservation.
pub fn PublicationOutputExport::advance(
  self : PublicationOutputExport,
  quantum : Int32,
  batch~ : Bool = false,
) -> (
  @execution.CompletedOutputExportAdvance?,
  Int32,
  PublicationOutputExportIssue?,
) {
  guard self.advance_workspace_slots() is Some(slots) else {
    return (None, 0, Some(InvalidState))
  }
  advance_publication_output_stream(self.stream, quantum, slots, batch)
}

///|
/// Retain only the receipts from the first pass over the Native save output.
pub fn PublicationOutputExport::start_identity(
  self : PublicationOutputExport,
) -> Result[Unit, PublicationOutputExportIssue] {
  guard self.advance_workspace_slots() is Some(_) else {
    return Err(InvalidState)
  }
  @execution.start_completed_output_hash_only(self.stream).map_err(issue => {
    Output(issue)
  })
}

///|
/// Use the checked physical array's exact bytes in the separate logical hash.
pub fn PublicationOutputExport::start_logical_mirror(
  self : PublicationOutputExport,
) -> Result[Unit, PublicationOutputExportIssue] {
  guard self.advance_workspace_slots() is Some(_) else {
    return Err(InvalidState)
  }
  @execution.start_completed_output_logical_mirror(self.stream).map_err(issue => {
    Output(issue)
  })
}

///|
pub fn PublicationOutputExport::take_mirrored_payload(
  self : PublicationOutputExport,
) -> Bytes? {
  @execution.take_completed_output_mirrored_payload(self.stream)
}

///|
/// Report the original export's byte limit failure without reopening it.
pub fn PublicationOutputExport::byte_refusal(
  self : PublicationOutputExport,
) -> @encode.OutputByteRefusal? {
  @execution.completed_output_export_byte_refusal(self.stream)
}

///|
/// Observe the actual UTF-8 work of the identity pass.
pub fn PublicationOutputExport::emitted_bytes(
  self : PublicationOutputExport,
) -> Int32 {
  @execution.completed_output_export_emitted_bytes(self.stream)
}

///|
/// Advance the Native save's identity pass under a work and row allowance.
pub fn PublicationOutputExport::advance_whole_rows(
  self : PublicationOutputExport,
  quantum : Int32,
  max_rows : Int32,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> (
  @execution.CompletedOutputExportAdvance?,
  Int32,
  Int32,
  PublicationOutputExportIssue?,
) {
  guard self.advance_workspace_slots() is Some(slots) else {
    return (None, 0, 0, Some(InvalidState))
  }
  advance_publication_output_whole_rows(
    self.stream,
    quantum,
    slots,
    max_rows,
    fund_references,
  )
}

///|
fn PublicationOutputExport::advance_workspace_slots(
  self : PublicationOutputExport,
) -> Int32? {
  if self.receipt is Some(_) || self.retained is Some(EffectResult(_, _)) {
    return None
  }
  @execution.completed_output_export_workspace_slots(
    self.replay_values,
    self.replay_wire,
  )
}

///|
fn advance_publication_output_stream(
  stream : @execution.CompletedOutputExport,
  quantum : Int32,
  slots : Int32,
  batch : Bool,
) -> (
  @execution.CompletedOutputExportAdvance?,
  Int32,
  PublicationOutputExportIssue?,
) {
  let result = @execution.advance_completed_output_export(
    stream,
    quantum,
    slots,
    batch~,
  )
  let used = @execution.completed_output_export_poll_steps(stream)
  match result {
    Ok(progress) => (Some(progress), used, None)
    Err(issue) => (None, used, Some(Output(issue)))
  }
}

///|
fn advance_publication_output_whole_rows(
  stream : @execution.CompletedOutputExport,
  quantum : Int32,
  slots : Int32,
  max_rows : Int32,
  fund_references : ((Int64, Int64) -> Bool)?,
) -> (
  @execution.CompletedOutputExportAdvance?,
  Int32,
  Int32,
  PublicationOutputExportIssue?,
) {
  let result = @execution.advance_completed_output_export_whole_rows(
    stream,
    quantum,
    slots,
    max_rows,
    fund_references~,
  )
  let used = @execution.completed_output_export_poll_steps(stream)
  match result {
    Ok((progress, rows)) => (Some(progress), used, rows, None)
    Err(issue) => (None, used, 0, Some(Output(issue)))
  }
}

///|
pub fn PublicationOutputExport::rows_complete(
  self : PublicationOutputExport,
) -> Result[Bool, PublicationOutputExportIssue] {
  if self.receipt is Some(_) || self.retained is Some(EffectResult(_, _)) {
    return Err(InvalidState)
  }
  @execution.completed_output_export_rows_complete(self.stream).map_err(issue => {
    Output(issue)
  })
}

///|
/// Finish the canonical traversal. The returned tail must still be accepted
/// by durable storage before the receipt can be bound to a representation.
pub fn PublicationOutputExport::finish(
  self : PublicationOutputExport,
) -> Result[String, PublicationOutputExportIssue] {
  if self.receipt is Some(_) || self.retained is Some(EffectResult(_, _)) {
    return Err(InvalidState)
  }
  match @execution.finish_completed_relation_export(self.stream) {
    Ok((receipt, tail)) => {
      self.receipt = Some(receipt)
      Ok(tail)
    }
    Err(issue) => Err(Output(issue))
  }
}

///|
fn PublicationOutputExport::content_identity(
  self : PublicationOutputExport,
) -> Result[(String, Int32, Int32, Int32), PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(
    @execution.output_stream_identity(
      @execution.completed_relation_export_content(receipt),
    ),
  )
}

///|
pub fn PublicationOutputExport::content_cid(
  self : PublicationOutputExport,
) -> Result[String, PublicationOutputExportIssue] {
  self.content_identity().map(value => value.0)
}

///|
pub fn PublicationOutputExport::content_bytes(
  self : PublicationOutputExport,
) -> Result[Int32, PublicationOutputExportIssue] {
  self.content_identity().map(value => value.1)
}

///|
/// Match an exact writer handoff to the finished canonical output. The
/// accepting sink must have taken its bytes from this same export.
pub fn PublicationOutputExport::staged_payload_digest(
  self : PublicationOutputExport,
  request : @payload.PublicationPayloadRequest,
  accepted_bytes : Int64,
  max_row_depth : Int32,
) -> Result[String, PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  let (rows, bytes, _, depth, _) = @execution.completed_relation_export_scalar_geometry(
    receipt,
  )
  // The row frame's limit excludes the outer array counted by the writer.
  guard accepted_bytes == bytes.to_int64() &&
    accepted_bytes == @payload.publication_payload_request_max_bytes(request) &&
    rows.to_int64() == @payload.publication_payload_request_row_count(request) &&
    max_row_depth >= 1 &&
    max_row_depth <= 64 &&
    depth <= max_row_depth + 1 &&
    self.logical_relation_cid() is Ok(logical) &&
    logical == @payload.publication_payload_request_logical_relation(request) else {
    return Err(InvalidState)
  }
  self.content_cid()
}

///|
pub fn PublicationOutputExport::content_nodes(
  self : PublicationOutputExport,
) -> Result[Int32, PublicationOutputExportIssue] {
  self.content_identity().map(value => value.2)
}

///|
pub fn PublicationOutputExport::row_count(
  self : PublicationOutputExport,
) -> Result[Int32, PublicationOutputExportIssue] {
  self.content_identity().map(value => value.3)
}

///|
pub fn PublicationOutputExport::logical_relation_cid(
  self : PublicationOutputExport,
) -> Result[String, PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(receipt),
    ),
  )
}

///|
/// Lend the Source identity already measured by this exact completed export.
/// The caller still needs the Source owner's receipt to issue observation.
pub fn PublicationOutputExport::captured_source_identity(
  self : PublicationOutputExport,
  source : @query.CapturedInputSource,
) -> Result[@query.CapturedSourceRelationIdentity, PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  @query.captured_source_relation_identity_from_export(source, receipt).map_err(issue => {
      Source(issue)
    },
  )
}

///|
pub fn PublicationOutputExport::result_schema_cid(
  self : PublicationOutputExport,
) -> Result[String, PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(
    @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(receipt),
    ),
  )
}

///|
pub fn PublicationOutputExport::result_schema_wire(
  self : PublicationOutputExport,
) -> Result[String, PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(
    @execution.relation_schema_wire(
      @execution.completed_relation_export_schema_identity(receipt),
    ),
  )
}

///|
pub fn PublicationOutputExport::result_fields(
  self : PublicationOutputExport,
) -> Result[Array[String], PublicationOutputExportIssue] {
  self.result_field_names_view().map(fields => fields.to_owned())
}

///|
pub fn PublicationOutputExport::fixed_result_fields(
  self : PublicationOutputExport,
) -> Result[FixedArray[String], PublicationOutputExportIssue] {
  self.result_field_names_view().map(fields => FixedArray::from_array(fields))
}

///|
fn PublicationOutputExport::result_field_names_view(
  self : PublicationOutputExport,
) -> Result[ArrayView[String], PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  // The receipt enumerates the canonical schema map. A checked Result's field
  // declaration supplies presentation order, independently of payload key order.
  let exported = @execution.completed_relation_export_field_names_view(receipt)
  match self.declared_fields {
    Some(fields) => {
      guard fields.length() == exported.length() else {
        return Err(InvalidState)
      }
      for field in fields {
        guard exported.contains(field) else { return Err(InvalidState) }
      }
      Ok(fields[:])
    }
    None => Ok(exported)
  }
}

///|
pub fn PublicationOutputExport::codec_contract_cid(
  self : PublicationOutputExport,
) -> Result[String, PublicationOutputExportIssue] {
  guard self.receipt is Some(_) else { return Err(InvalidState) }
  Ok(@execution.ordered_rows_canonical_contract_cid())
}

///|
pub fn PublicationOutputExport::schema_usage(
  self : PublicationOutputExport,
) -> Result[(Int32, Int32, Int32), PublicationOutputExportIssue] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(
    @execution.relation_schema_usage(
      @execution.completed_relation_export_schema_identity(receipt),
    ),
  )
}

///|
/// Return measurement established by the same successful traversal as the
/// logical Relation and physical content identities.
pub fn PublicationOutputExport::measurement(
  self : PublicationOutputExport,
) -> Result[
  @execution.CompletedRelationExportMeasurement,
  PublicationOutputExportIssue,
] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(@execution.completed_relation_export_measurement(receipt))
}

///|
pub fn PublicationOutputExport::fixed_measurement(
  self : PublicationOutputExport,
) -> Result[
  @execution.CompletedRelationExportFixedMeasurement,
  PublicationOutputExportIssue,
] {
  guard self.receipt is Some(receipt) else { return Err(InvalidState) }
  Ok(@execution.completed_relation_export_fixed_measurement(receipt))
}

///|
/// Measure the same three public Result metadata bodies before they allocate.
/// The original Definition and finished receipt supply the selected Result.
pub fn PublicationOutputExport::captured_effect_metadata_geometry(
  self : PublicationOutputExport,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  refs : (String, Array[String], String, String, String),
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  PublicationOutputExportIssue,
] {
  if !(self.retained is Some(EffectResult(_, _)) &&
    self.retained_effect_result_available()) {
    return Err(InvalidState)
  }
  self.result_metadata_geometry(
    invocation, retention, refs, max_bytes, max_nodes, max_depth,
  )
}

///|
/// Quote the completed managed Result's same closed evidence and Artifact
/// constructors. Borrow the receipt from this exact captured Run.
pub fn PublicationOutputExport::captured_managed_metadata_geometry(
  self : PublicationOutputExport,
  run : @strategy.CapturedDAG,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  refs : (String, Array[String], String, String, String),
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  PublicationOutputExportIssue,
] {
  if !(self.retained is Some(Any(borrow)) &&
    @strategy.captured_any_result_borrow_available(borrow) &&
    self.matches_captured_run(run)) {
    return Err(InvalidState)
  }
  self.result_metadata_geometry(
    invocation, retention, refs, max_bytes, max_nodes, max_depth,
  )
}

///|
fn PublicationOutputExport::result_metadata_geometry(
  self : PublicationOutputExport,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  refs : (String, Array[String], String, String, String),
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  PublicationOutputExportIssue,
] {
  guard self.definition is Some(definition) && self.receipt is Some(receipt) else {
    return Err(InvalidState)
  }
  let (computation, inputs, scope, policy, authority) = refs
  @publication.local_result_metadata_construction_geometry(
    @publication.publication_contract_identity(definition),
    @publication.publication_contract_identity(invocation),
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(receipt),
    ),
    @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(receipt),
    ),
    computation,
    inputs,
    scope,
    policy,
    @publication.result_export_issuer_id(),
    authority,
    @publication.publication_contract_identity(retention),
    @execution.completed_relation_export_measurement(receipt).row_count,
    max_bytes,
    max_nodes,
    max_depth,
  )
  .map(shapes => {
    [
      ("derivation_evidence", shapes[0]),
      ("ordering_evidence", shapes[1]),
      ("result_artifact", shapes[2]),
    ]
  })
  .map_err(issue => Evidence(issue))
}

///|
/// Retained contracts and carriers only. The original Result, Definition,
/// receipt, field names and stream remain owned by the checked capture and
/// compilation. The caller funds this depth-bounded walk before entry.
pub fn PublicationOutputExport::captured_effect_metadata_retained_bytes(
  self : PublicationOutputExport,
  nodes : Int32,
  depth : Int32,
) -> Int64? {
  guard self.retained is Some(EffectResult(_, _)) &&
    self.evidence is Some(evidence) &&
    self.artifact is Some(artifact) else {
    return None
  }
  let mut retained = @execution.preparation_representation_cost({
    record_headers: 10L,
    reference_slots: 24L,
    scalar_words: 12L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  for
    contract in [
      @publication.result_ordering_derivation_contract(evidence),
      @publication.result_ordering_evidence_contract(evidence),
      artifact,
    ] {
    guard local_effect_contract_retained_bytes(contract, nodes, depth)
      is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return None
    }
    retained = total
  }
  Some(retained)
}

///|
pub fn PublicationOutputExport::issue_result_evidence(
  self : PublicationOutputExport,
  computation_contract_cid : String,
  input_relation_cids : Array[String],
  scope_cid : String,
  effective_data_policy_cid : String,
  authority_scope_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, PublicationOutputExportIssue] {
  guard self.retained_effect_result_available() && self.receipt is Some(receipt) else {
    return Err(InvalidState)
  }
  guard self.definition is Some(definition) else { return Err(InvalidState) }
  if self.evidence is Some(_) {
    return Err(InvalidState)
  }
  match
    @publication.issue_result_occurrence_evidence(
      definition,
      @execution.logical_relation_cid(
        @execution.completed_relation_export_identity(receipt),
      ),
      @execution.relation_schema_cid(
        @execution.completed_relation_export_schema_identity(receipt),
      ),
      computation_contract_cid,
      input_relation_cids,
      scope_cid,
      effective_data_policy_cid,
      @publication.result_export_issuer_id(),
      authority_scope_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(evidence) => {
      self.evidence = Some(evidence)
      Ok(())
    }
    Err(issue) => Err(Evidence(issue))
  }
}

///|
pub fn PublicationOutputExport::definition(
  self : PublicationOutputExport,
) -> Result[@publication.PublicationContract, PublicationOutputExportIssue] {
  guard self.definition is Some(value) else { return Err(InvalidState) }
  Ok(value)
}

///|
pub fn PublicationOutputExport::derivation(
  self : PublicationOutputExport,
) -> Result[@publication.PublicationContract, PublicationOutputExportIssue] {
  guard self.receipt is Some(_) && self.evidence is Some(evidence) else {
    return Err(InvalidState)
  }
  Ok(@publication.result_ordering_derivation_contract(evidence))
}

///|
pub fn PublicationOutputExport::ordering(
  self : PublicationOutputExport,
) -> Result[@publication.PublicationContract, PublicationOutputExportIssue] {
  guard self.receipt is Some(_) && self.evidence is Some(evidence) else {
    return Err(InvalidState)
  }
  Ok(@publication.result_ordering_evidence_contract(evidence))
}

///|
pub fn PublicationOutputExport::issue_artifact(
  self : PublicationOutputExport,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract, PublicationOutputExportIssue] {
  guard self.retained_effect_result_available() && self.receipt is Some(receipt) else {
    return Err(InvalidState)
  }
  guard self.definition is Some(definition) else { return Err(InvalidState) }
  guard self.evidence is Some(evidence) else { return Err(InvalidState) }
  if self.artifact is Some(_) {
    return Err(InvalidState)
  }
  let rows = @execution.output_stream_identity(
      @execution.completed_relation_export_content(receipt),
    ).3
  match
    @publication.issue_complete_result_artifact(
      definition,
      invocation,
      evidence,
      retention,
      rows.to_int64(),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(artifact) => {
      self.artifact = Some(artifact)
      Ok(artifact)
    }
    Err(issue) => Err(Artifact(issue))
  }
}

///|
pub fn PublicationOutputExport::admit_captured_snapshot(
  self : PublicationOutputExport,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.CapturedResultSnapshot, PublicationOutputExportIssue] {
  let preparation = match
    self.start_captured_snapshot(max_wire_bytes, max_nodes, max_depth) {
    Ok(preparation) => preparation
    Err(issue) => return Err(issue)
  }
  while true {
    match preparation.advance(64) {
      Err(issue) => return Err(issue)
      Ok((true, _)) => return preparation.finish()
      Ok((false, _)) => ()
    }
  } nobreak {
    Err(InvalidState)
  }
}

///|
pub fn PublicationOutputExport::cancel(self : PublicationOutputExport) -> Unit {
  if self.retained is Some(EffectResult(_, _)) {
    self.receipt = None
    self.evidence = None
    self.artifact = None
    // The original Effect export and pin remain live until their own close.
    return
  }
  match self.receipt {
    Some(receipt) => {
      @execution.cancel_completed_relation_export_receipt(receipt)
      self.receipt = None
      self.evidence = None
      self.artifact = None
    }
    None => @execution.cancel_completed_output_export(self.stream)
  }
  if self.retained is Some(borrow) {
    match borrow {
      Cells(borrow) =>
        @strategy.release_captured_result_borrow(borrow) |> ignore
      Any(borrow) =>
        @strategy.release_captured_any_result_borrow(borrow) |> ignore
      EffectResult(_, _) => ()
    }
    self.retained = None
  }
}

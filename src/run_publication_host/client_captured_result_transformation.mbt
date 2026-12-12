///|
/// The Result borrow stays with this preparation until cancellation or its
/// transfer to the finished publication export. It is not a new Run owner.
pub struct CapturedClientResultTransformation {
  preparation : ClientResultTransformationPreparation
  mut borrow : PublicationResultRetention?
  mut finish_handoff : Ref[PublicationOutputExport?]?
}

///|
pub(all) enum CapturedClientResultTransformationIssue {
  ForeignSelection
  InvalidState
  Retain(@strategy.RunIssue)
  Transform(ClientResultTransformationIssue)
}

///|
/// A supplied Source input gives the same checked Program a physical graph
/// view. The logical Result selection follows its original occurrence; it
/// does not require that view to be the original graph allocation. The live
/// Run, completion and bridge still pass their existing export checks below.
fn captured_client_result_selection_matches(
  selection : ClientResultTransformation,
  run : @strategy.CapturedDAG,
  result : Int32,
) -> Bool {
  let graph = @strategy.captured_dag_graph(run)
  guard selection.result == result &&
    physical_equal(
      @strategy.graph_program(graph),
      @strategy.graph_program(selection.owner.graph),
    ) &&
    @strategy.graph_result_occurrence(graph, result) is Some(occurrence) else {
    return false
  }
  physical_equal(occurrence, selection.occurrence)
}

///|
pub fn start_captured_client_result_transformation(
  selection : ClientResultTransformation,
  run : @strategy.CapturedDAG,
  result : Int32,
  limits : PublicationOutputExportLimits,
  converted_output? : @execution.CompletedOutput,
  max_pins~ : Int32 = 0,
) -> Result[
  CapturedClientResultTransformation,
  CapturedClientResultTransformationIssue,
] {
  if !captured_client_result_selection_matches(selection, run, result) {
    return Err(ForeignSelection)
  }
  start_captured_result_publication_export(
    run,
    result,
    limits,
    converted_output?,
    max_pins~,
  )
}

///|
fn captured_result_publication_binding(
  run : @strategy.CapturedDAG,
  result : Int32,
  definition? : @publication.PublicationContract,
) -> Result[
  (Int32, @execution.ManagedResultOccurrence, @publication.PublicationContract),
  CapturedClientResultTransformationIssue,
] {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_result_task(graph, result) is Some(task) &&
    @strategy.graph_result_occurrence(graph, result) is Some(occurrence) &&
    @strategy.graph_result_name(graph, result) is Some(name) else {
    return Err(ForeignSelection)
  }
  let program = @strategy.graph_program_definition_cid(graph)
  if definition is Some(original) {
    if @publication.result_definition_contract_matches(original, program, name) {
      return Ok((task, occurrence, original))
    }
    return Err(ForeignSelection)
  }
  match @publication.prepare_result_definition(program, name) {
    Ok(value) =>
      Ok((task, occurrence, @publication.result_definition_contract(value)))
    Err(_) => Err(ForeignSelection)
  }
}

///|
/// Acquire the exact checked Result pin before starting bounded preparation.
/// Source and cell representations use their existing export owner; a retained
/// managed representation must instead provide its exact re-admission bridge.
pub fn start_captured_result_publication_export(
  run : @strategy.CapturedDAG,
  result : Int32,
  limits : PublicationOutputExportLimits,
  converted_output? : @execution.CompletedOutput,
  max_pins~ : Int32 = 0,
) -> Result[
  CapturedClientResultTransformation,
  CapturedClientResultTransformationIssue,
] {
  let (task, occurrence, definition) = match
    captured_result_publication_binding(run, result) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let graph = @strategy.captured_dag_graph(run)
  guard captured_result_publication_row_ceiling(graph, result, occurrence)
    is Ok(row_ceiling) else {
    return Err(ForeignSelection)
  }
  let ceiling = if max_pins == 0 {
    @strategy.graph_result_count(graph) + 1
  } else {
    max_pins
  }
  if task < @strategy.captured_compute_first_task(run) {
    if converted_output is Some(_) {
      return Err(ForeignSelection)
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
      return Err(Transform(Output(Unavailable)))
    }
    if row_ceiling is Some(maximum) && rows.to_int64() > maximum {
      @strategy.release_captured_any_result_borrow(borrow) |> ignore
      return Err(Transform(Output(Admission(CaptureLimit))))
    }
    match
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
      Ok(preparation) =>
        Ok({
          preparation: { occurrence, definition, preparation, limits, },
          borrow: Some(Any(borrow)),
          finish_handoff: None,
        })
      Err(issue) => {
        @strategy.release_captured_any_result_borrow(borrow) |> ignore
        Err(Transform(Output(issue)))
      }
    }
  } else {
    let borrow = match
      @strategy.borrow_captured_result_completion(
        run, task, occurrence, ceiling,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Retain(issue))
    }
    let materialized = @strategy.captured_result_borrow_output(borrow)
    if row_ceiling is Some(maximum) &&
      @execution.completed_row_count(materialized).to_int64() > maximum {
      @strategy.release_captured_result_borrow(borrow) |> ignore
      return Err(Transform(Output(Admission(CaptureLimit))))
    }
    let output = match converted_output {
      None => materialized
      Some(converted) => {
        if !@execution.completed_output_same_occurrence(materialized, converted) {
          @strategy.release_captured_result_borrow(borrow) |> ignore
          return Err(ForeignSelection)
        }
        converted
      }
    }
    match
      start_result_publication_export(output, occurrence, definition, limits) {
      Ok(preparation) =>
        Ok({ preparation, borrow: Some(Cells(borrow)), finish_handoff: None, })
      Err(issue) => {
        @strategy.release_captured_result_borrow(borrow) |> ignore
        Err(Transform(issue))
      }
    }
  }
}

///|
/// Managed rows must come from this live completion's re-admission bridge.
/// Matching a schema, row CID, or checked occurrence alone is insufficient.
pub fn[T] start_captured_managed_result_transformation(
  selection : ClientResultTransformation,
  run : @strategy.CapturedDAG,
  result : Int32,
  managed : @execution.ManagedCompletedOutput[T],
  bridge : @execution.ManagedPublicationBridge[T],
  output : @execution.CompletedOutput,
  limits : PublicationOutputExportLimits,
  max_pins~ : Int32 = 0,
) -> Result[
  CapturedClientResultTransformation,
  CapturedClientResultTransformationIssue,
] {
  if !captured_client_result_selection_matches(selection, run, result) {
    return Err(ForeignSelection)
  }
  start_captured_managed_result_publication_export(
    run,
    result,
    managed,
    bridge,
    output,
    limits,
    max_pins~,
  )
}

///|
/// Without an extra Client selection, managed publication must still retain
/// this Run's exact Result and verify the live bridge's completed generation.
pub fn[T] start_captured_managed_result_publication_export(
  run : @strategy.CapturedDAG,
  result : Int32,
  managed : @execution.ManagedCompletedOutput[T],
  bridge : @execution.ManagedPublicationBridge[T],
  output : @execution.CompletedOutput,
  limits : PublicationOutputExportLimits,
  max_pins~ : Int32 = 0,
  definition? : @publication.PublicationContract,
) -> Result[
  CapturedClientResultTransformation,
  CapturedClientResultTransformationIssue,
] {
  start_captured_managed_result_export(
    run,
    result,
    managed,
    output,
    limits,
    max_pins,
    definition?,
    verify=Some((preparation, occurrence) => {
      @execution.managed_publication_bridge_matches_result_export(
        bridge, managed, preparation, occurrence,
      )
    }),
  )
}

///|
/// Borrow the producer table sealed by the exact managed completion. The
/// captured Result pin fences the borrowed table until its export closes.
pub fn[T] start_captured_original_managed_result_publication_export(
  run : @strategy.CapturedDAG,
  result : Int32,
  managed : @execution.ManagedCompletedOutput[T],
  output : @execution.CompletedOutput,
  limits : PublicationOutputExportLimits,
) -> Result[
  CapturedClientResultTransformation,
  CapturedClientResultTransformationIssue,
] {
  guard @execution.managed_completed_output_original_occurrence(managed)
    is Some(original) &&
    @execution.completed_output_occurrence_matches_original(original, output) else {
    return Err(ForeignSelection)
  }
  start_captured_managed_result_export(run, result, managed, output, limits, 0)
}

///|
fn[T] start_captured_managed_result_export(
  run : @strategy.CapturedDAG,
  result : Int32,
  managed : @execution.ManagedCompletedOutput[T],
  output : @execution.CompletedOutput,
  limits : PublicationOutputExportLimits,
  max_pins : Int32,
  definition? : @publication.PublicationContract,
  verify~ : ((
    @execution.CompletedResultRelationExportPreparation,
    @execution.ManagedResultOccurrence,
  ) -> Bool)? = None,
) -> Result[
  CapturedClientResultTransformation,
  CapturedClientResultTransformationIssue,
] {
  let (task, occurrence, definition) = match
    captured_result_publication_binding(run, result, definition?) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let graph = @strategy.captured_dag_graph(run)
  guard captured_result_publication_row_ceiling(graph, result, occurrence)
    is Ok(row_ceiling) else {
    return Err(ForeignSelection)
  }
  let ceiling = if max_pins == 0 {
    @strategy.graph_result_count(graph) + 1
  } else {
    max_pins
  }
  let borrow = match
    @strategy.borrow_captured_any_result_output(run, task, occurrence, ceiling) {
    Ok(value) => value
    Err(issue) => return Err(Retain(issue))
  }
  if !@strategy.captured_any_result_borrow_matches_managed(borrow, managed) {
    @strategy.release_captured_any_result_borrow(borrow) |> ignore
    return Err(ForeignSelection)
  }
  guard @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) else {
    @strategy.release_captured_any_result_borrow(borrow) |> ignore
    return Err(Transform(Output(Unavailable)))
  }
  if row_ceiling is Some(maximum) && rows.to_int64() > maximum {
    @strategy.release_captured_any_result_borrow(borrow) |> ignore
    return Err(Transform(Output(Admission(CaptureLimit))))
  }
  let source = if verify is None {
    @execution.restrict_completed_output(output, () => {
      @strategy.captured_any_result_borrow_available(borrow)
    })
  } else {
    output
  }
  let preparation = match
    start_result_publication_export(source, occurrence, definition, limits) {
    Ok(value) => value
    Err(issue) => {
      @strategy.release_captured_any_result_borrow(borrow) |> ignore
      return Err(Transform(issue))
    }
  }
  if verify is Some(check) && !check(preparation.preparation, occurrence) {
    preparation.cancel() |> ignore
    @strategy.release_captured_any_result_borrow(borrow) |> ignore
    return Err(ForeignSelection)
  }
  Ok({ preparation, borrow: Some(Any(borrow)), finish_handoff: None, })
}

///|
pub fn CapturedClientResultTransformation::advance(
  self : CapturedClientResultTransformation,
  quantum : Int32,
  before_metadata~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[(Bool, Int32), CapturedClientResultTransformationIssue] {
  if self.borrow is None {
    return Err(InvalidState)
  }
  self.preparation
  .advance(quantum, before_metadata~)
  .map_err(issue => Transform(issue))
}

///|
/// Advance one bounded Wait slice and finish the original export in that
/// same slice when the transformation is ready.
pub fn CapturedClientResultTransformation::advance_and_finish(
  self : CapturedClientResultTransformation,
  quantum : Int32,
) -> Result[PublicationOutputExport?, CapturedClientResultTransformationIssue] {
  self
  .advance(quantum)
  .bind(progress => {
    if progress.0 {
      self.finish().map(stream => Some(stream))
    } else {
      Ok(None)
    }
  })
}

///|
/// Preserve work consumed by a failed poll. The original transport meters
/// this delta before interpreting the semantic refusal or cancelling custody.
pub fn CapturedClientResultTransformation::advance_progress(
  self : CapturedClientResultTransformation,
  quantum : Int32,
) -> (Bool, Int32, CapturedClientResultTransformationIssue?) {
  if self.borrow is None {
    return (false, 0, Some(InvalidState))
  }
  let (ready, work, issue) = self.preparation.advance_progress(quantum)
  (ready, work, issue.map(value => Transform(value)))
}

///|
/// Existing live Result pins carry the exact captured Run. No new identity,
/// producer read, body admission or retention owner is constructed here.
pub fn captured_client_result_transformation_matches_run(
  value : CapturedClientResultTransformation,
  run : @strategy.CapturedDAG,
) -> Bool {
  match value.borrow {
    Some(Cells(borrow)) =>
      @strategy.captured_result_borrow_matches_run(borrow, run)
    Some(Any(borrow)) | Some(EffectResult(borrow, _)) =>
      @strategy.captured_any_result_borrow_matches_run(borrow, run)
    None => false
  }
}

///|
/// Callback-free custody fence for a synchronous original work view. Immutable
/// Run correspondence is checked at the fresh outer boundary above.
pub fn captured_client_result_transformation_retained(
  value : CapturedClientResultTransformation,
) -> Bool {
  value.borrow is Some(_)
}

///|
pub fn CapturedClientResultTransformation::finish(
  self : CapturedClientResultTransformation,
  handoff~ : Ref[PublicationOutputExport?]? = None,
) -> Result[PublicationOutputExport, CapturedClientResultTransformationIssue] {
  guard self.borrow is Some(borrow) && self.finish_handoff is None else {
    return Err(InvalidState)
  }
  if handoff is Some(cell) && cell.val is Some(_) {
    return Err(InvalidState)
  }
  self.finish_handoff = handoff
  match self.preparation.finish() {
    Ok(exported) => {
      // The held cell becomes inspectable before the borrow moves.
      if handoff is Some(cell) {
        cell.val = Some(exported)
      }
      exported.retained = Some(borrow)
      self.borrow = None
      Ok(exported)
    }
    Err(issue) => Err(Transform(issue))
  }
}

///|
pub fn CapturedClientResultTransformation::cancel(
  self : CapturedClientResultTransformation,
) -> Unit {
  if self.finish_handoff is Some(cell) && cell.val is Some(output) {
    // Interrupted after publishing the export into the cell but before
    // clearing the original borrow: cancel it through the original owner.
    if self.borrow is Some(_) {
      output.retained = None
    }
    output.cancel()
    cell.val = None
  }
  if self.borrow is Some(borrow) {
    self.preparation.cancel() |> ignore
    match borrow {
      Cells(borrow) =>
        @strategy.release_captured_result_borrow(borrow) |> ignore
      Any(borrow) =>
        @strategy.release_captured_any_result_borrow(borrow) |> ignore
      EffectResult(_, _) => ()
    }
    self.borrow = None
  }
}

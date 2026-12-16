///|
/// Physical output conversion from the original retained Compute owner into
/// the existing all-Named-Results publication owner. No Source or task is
/// reopened. Current Run/publication authority belongs to the calling Host.
pub fn ResidentSourceCompute::prepare_result_publication(
  self : ResidentSourceCompute,
  service : @native_publication.NativeRunPublicationService,
  context : @native_publication.NativeEffectFreeRunContext,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  ResidentSourceResultPublicationIssue,
] {
  // Effect Runs keep their own capture/receipt owner; never publish them by
  // omitting their Effect obligations from an Effect-free receipt.
  if self.stopping || self.effect_run is Some(_) {
    return Err(Unavailable)
  }
  let graph = @strategy.captured_dag_graph(self.run)
  let count = @strategy.graph_result_count(graph)
  if count < 1 || results.length() != count {
    return Err(Publication(Prepare(InvalidCapturedRun)))
  }
  let converted : Array[@execution.CompletedOutput?] = []
  let by_task : Map[Int32, @execution.CompletedOutput?] = Map([])
  for result in 0..<count {
    guard @strategy.graph_result_task(graph, result) is Some(task) else {
      return Err(Unavailable)
    }
    let output = match by_task.get(task) {
      Some(output) => output
      None =>
        match self.read_publication_task_output(task, limits) {
          Ok(output) => {
            by_task[task] = output
            output
          }
          Err(issue) => return Err(Output(issue))
        }
    }
    converted.push(output)
  }
  @native_publication.prepare_captured_effect_free_run_publication_native(
    service,
    self.run,
    context,
    results,
    intent,
    occurrence,
    limits,
    converted_outputs=converted,
  ).map_err(issue => Publication(issue))
}

///|
pub(all) enum ResidentSourceResultPublicationIssue {
  Unavailable
  Output(@duckdb_native.NativeStandardRunPublicationIssue)
  Publication(@native_publication.NativeCapturedRunPublicationPreparationIssue)
}

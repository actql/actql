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
  managed_result~ : ((Int32) -> Result[
    @host.PublicationOutputExport?,
    ResidentSourceResultPublicationIssue,
  ])? = None,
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
  let exports : Array[@host.PublicationOutputExport] = []
  let by_task : Map[Int32, @execution.CompletedOutput?] = Map([])
  fn result_export(
    result : Int32,
  ) -> Result[
    @host.PublicationOutputExport,
    ResidentSourceResultPublicationIssue,
  ] {
    if managed_result is Some(prepare) {
      match prepare(result) {
        Ok(Some(output)) => return Ok(output)
        Ok(None) => ()
        Err(issue) => return Err(issue)
      }
    }
    guard @strategy.graph_result_task(graph, result) is Some(task) else {
      return Err(Unavailable)
    }
    let converted = match by_task.get(task) {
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
    @host.prepare_captured_result_publication_export(
      self.run,
      result,
      limits,
      converted_output?=converted,
    ).map_err(issue => Publication(Prepare(Export(issue))))
  }
  for result in 0..<count {
    match result_export(result) {
      Ok(output) => exports.push(output)
      Err(issue) => {
        for output in exports {
          output.cancel()
        }
        return Err(issue)
      }
    }
  }
  @native_publication.prepare_exported_effect_free_run_publication_native(
    service,
    self.run,
    context,
    exports,
    results,
    intent,
    occurrence,
  ).map_err(issue => Publication(issue))
}

///|
pub(all) enum ResidentSourceResultPublicationIssue {
  Unavailable
  Output(@duckdb_native.NativeStandardRunPublicationIssue)
  ManagedOutput(@local.LocalValuesResultExportIssue)
  Publication(@native_publication.NativeCapturedRunPublicationPreparationIssue)
}

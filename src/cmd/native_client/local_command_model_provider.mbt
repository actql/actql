///|
// Register only the compile-selected task. The deferred callbacks borrow the
// current command slot; the module does not retain a second Read or Work.
fn LocalCommandPreparationOriginal::configured_native_model_provider(
  self : Self,
  business : LocalCommandBusinessOriginal,
  graph : @run_host.ClientInferPlanGraph,
  limits : @infer.Limits,
  index : Int32,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
) -> @local_compute.ManagedProvider {
  @local_host.native_original_managed_model_provider(
    graph,
    limits,
    index,
    prefix,
    suffix,
    () => business.model_work.get(index),
    () => {
      business.model_run.bind(model => {
        if model.requirements is Some(_) || model.owner.has_whole_sources() {
          Some(model.owner)
        } else {
          None
        }
      })
    },
    issue => self.retain_primary(CommandBusinessModel(issue)),
    group=Some(() => business.model_work),
  )
}

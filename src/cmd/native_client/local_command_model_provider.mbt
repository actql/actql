///|
// Register only the compile-selected task. The deferred callbacks borrow the
// current command slot; the module does not retain a second Read or Work.
fn LocalCommandPreparationOriginal::configured_native_model_provider(
  self : Self,
  business : LocalCommandBusinessOriginal,
  selection : LocalCommandModelCompilation,
  index : Int32,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
) -> @local_compute.ManagedProvider {
  let limits = selection.bounds[index]
  let graph = selection.graphs[index]
  let retain_issue = issue => self.retain_primary(CommandBusinessModel(issue))
  @local_host.native_original_managed_model_provider(
    graph,
    limits,
    prefix,
    () => business.model_work.get(index),
    (work, inputs) => {
      guard business.model_run is Some(model) &&
        physical_equal(model.owner.graphs()[index], graph) &&
        (model.requirements is Some(_) || model.owner.has_whole_sources()) else {
        return Err(@infer.InvalidAdvance)
      }
      model.owner
      .open(
        index,
        work,
        prefix,
        suffix,
        inputs,
        works=Some(business.model_work),
      )
      .map_err(issue => {
        retain_issue(issue)
        @infer.InvalidAdvance
      })
    },
    active => {
      business.model_run is Some(model) &&
      model.owner.retain_completed(index, active)
    },
    retain_issue,
  )
}

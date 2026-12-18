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
        physical_equal(model.owner.graphs()[index], graph) else {
        return Err(@infer.InvalidAdvance)
      }
      model
      .open_model_component(
        index,
        work,
        business.model_work,
        prefix,
        suffix,
        inputs,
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

///|
fn LocalCommandModelRun::open_model_component(
  self : Self,
  index : Int32,
  work : @local_host.NativeClientMockModelWork,
  works : Array[@local_host.NativeClientMockModelWork],
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  inputs : Array[@local_compute.ManagedProviderInput],
) -> Result[@infer.Execution, @local_host.NativeClientMockModelIssue] {
  let sources = self.whole_inputs.bind(values => values.sources.get(index))
  let graph = self.owner.graphs()[index]
  let (task, _, _) = @run_host.client_infer_occurrence_coordinates(
    graph.occurrence,
  )
  let count = @run_host.client_infer_occurrence_result_import_count(
    graph.occurrence,
  )
  let bindings = if sources is Some(_) && count > 0 {
    guard self.whole_inputs is Some(original) &&
      original.pending is Some((selected, bindings)) &&
      selected == task &&
      bindings.length() == count else {
      return Err(ForeignOriginal)
    }
    match
      work.check_model_output_dependency_ports(
        works,
        self.owner.completions(),
        bindings,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    // Local supplies its task inputs in the same order checked at staging.
    // Refuse a different Read before opening the Model child, even when it
    // was made from the same Result. The completed prefix will still prove
    // which original input it actually consumed before issuing CallScope.
    for index, (slot, _, _, position, read) in bindings {
      guard slot == index &&
        inputs.get(position) is Some(@local_compute.RelationInput(actual)) &&
        physical_equal(actual, read) &&
        @execution.producer_read_available(actual) else {
        return Err(ForeignOriginal)
      }
    }
    if !self.whole_result_inputs_current(original, task, bindings) {
      return Err(ForeignOriginal)
    }
    Some((original, bindings))
  } else {
    None
  }
  guard self.requirements is Some(_) || sources is Some(_) else {
    return Err(ForeignOriginal)
  }
  self.owner
  .open(index, work, prefix, suffix, inputs, sources~)
  .bind(active => {
    if bindings is Some((original, bindings)) {
      for (slot, artifact, manifest, _, _) in bindings {
        match
          @infer.bind_whole_result_artifact_input(
            active,
            slot,
            artifact,
            manifest,
            reader=work.model_output_dependency_reader(slot),
          ) {
          Err(issue) => return Err(Model(issue))
          Ok(_) => ()
        }
      }
      if !self.whole_result_inputs_current(original, task, bindings) {
        return Err(ForeignOriginal)
      }
      original.pending = None
    }
    Ok(active)
  })
}

///|
fn LocalCommandModelRun::whole_result_inputs_current(
  self : Self,
  original : LocalCommandWholeModelInputs,
  task : Int32,
  bindings : @local_host.NativeWholeModelResultInputs,
) -> Bool {
  self.whole_inputs is Some(current) &&
  physical_equal(current, original) &&
  current.pending is Some((selected, retained)) &&
  selected == task &&
  physical_equal(retained, bindings)
}

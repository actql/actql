///|
pub(all) enum NativeLocalModelModule {
  SourceFreeModelModule(@local.ClientInstalledManagedSourceFreePreparation)
  FileModelModule(@local.ClientInstalledManagedCapturePlan)
}

///|
/// Both entrances admit the checked Model modules against the same original
/// request and its full scope budget.
pub fn[Input] NativeLocalModelCompilationPlan::prepare_managed_model_plan(
  self : Self,
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  selected : NativeLocalModelModule,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[
  @local.ClientInstalledManagedModelPlan,
  @local.ClientInstalledManagedRunIssue,
] {
  let count = self.graphs.length()
  if count == 1 {
    let limits = self.bounds[0]
    return match selected {
      SourceFreeModelModule(original) =>
        @local.prepare_request_model_source_free_plan(
          parent,
          input,
          original,
          request,
          compiled,
          definition,
          self.occurrences[0],
          self.graphs[0],
          limits.model.ledger,
          limits.mapping.logical.max_live_value_bytes,
          limits.identity.wire.max_bytes.to_int64(),
          limits.input.rows.operation_entries,
          limits.input.rows.retained_entries,
          limits.input.rows.metadata_entries,
        )
      FileModelModule(original) =>
        @local.prepare_request_model_capture_plan(
          parent,
          input,
          original,
          request,
          compiled,
          definition,
          self.occurrences[0],
          self.graphs[0],
          limits.model.ledger,
          limits.mapping.logical.max_live_value_bytes,
          limits.identity.wire.max_bytes.to_int64(),
          limits.input.rows.operation_entries,
          limits.input.rows.retained_entries,
          limits.input.rows.metadata_entries,
        )
    }
  }
  if @local.reserve_request_models_plan_projection(parent, input, count)
    is Err(issue) {
    return Err(issue)
  }
  let ledger = Array(capacity=count)
  let retained = Array(capacity=count)
  let execution = Array(capacity=count)
  let mut reservations = 0L
  let mut holdings = 0L
  let mut delegations = 0L
  for limits in self.bounds {
    ledger.push(limits.model.ledger)
    retained.push(limits.mapping.logical.max_live_value_bytes)
    execution.push(limits.identity.wire.max_bytes.to_int64())
    reservations += limits.input.rows.operation_entries.to_int64()
    holdings += limits.input.rows.retained_entries.to_int64()
    delegations += limits.input.rows.metadata_entries.to_int64()
  }
  if reservations > 2147483647L ||
    holdings > 2147483647L ||
    delegations > 2147483647L {
    return Err(@local.ClientInstalledManagedRunIssue::InsufficientCapacity)
  }
  match selected {
    SourceFreeModelModule(original) =>
      @local.prepare_request_models_source_free_plan(
        parent,
        input,
        original,
        request,
        compiled,
        definition,
        self.occurrences,
        self.graphs,
        ledger,
        retained,
        execution,
        reservations.to_int(),
        holdings.to_int(),
        delegations.to_int(),
      )
    FileModelModule(original) =>
      @local.prepare_request_models_capture_plan(
        parent,
        input,
        original,
        request,
        compiled,
        definition,
        self.occurrences,
        self.graphs,
        ledger,
        retained,
        execution,
        reservations.to_int(),
        holdings.to_int(),
        delegations.to_int(),
      )
  }
}

///|
/// Bind each checked compiler component to the Work owned by its DAG slot.
pub fn NativeLocalModelCompilationPlan::managed_provider_factories(
  self : Self,
  works : () -> Array[NativeClientMockModelWork],
  reads : () -> NativeLocalModelReadOwnership?,
  issue : (NativeClientMockModelIssue) -> Unit,
) -> (
  Int32,
  ((
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider)?,
  ((
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider)?,
) {
  let component = (index, prefix, suffix) => {
    native_original_managed_model_provider(
      self.graphs[index],
      self.bounds[index],
      index,
      prefix,
      suffix,
      () => works().get(index),
      reads,
      issue,
      group=Some(works),
    )
  }
  if self.graphs.length() == 1 {
    (1, Some((_, prefix, suffix) => component(0, prefix, suffix)), None)
  } else {
    (
      0,
      None,
      Some((index, _, prefix, suffix) => component(index, prefix, suffix)),
    )
  }
}

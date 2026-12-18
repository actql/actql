///|
fn InstalledLocalSubmission::prepare_original_model_run_plan(
  self : Self,
  parent : @client.ClientRequestPreparation[InstalledLocalSubmissionInput],
  input : InstalledLocalSubmissionInput,
  original : InstalledLocalModelRequest,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  run : @installed_host.NativeLocalValuesRunDefinition,
  contracts : @client.ClientInstalledSequenceContracts,
) -> Result[
  (@client.ClientInstalledManagedModelPlan, @client.ClientLocalRequirements?),
  InstalledLocalSubmissionIssue,
] {
  let { occurrence, graph, bounds, compilation, .. } = original
  let component_factory = Some((_, prefix, suffix) => {
    self.original_model_provider(graph, bounds, prefix, suffix)
  })
  if @host.prepared_client_has_checked_sources(prepared) {
    guard self.file.declared_sources() is Some(sources) else {
      return Err(UnsupportedProfile)
    }
    self.file
    .prepare_original_local_file_model_module(
      parent,
      input,
      prepared,
      request,
      run.compiled,
      run.definition,
      compilation,
      sources,
      contracts,
      1,
      component_factory,
      None,
    )
    .map_err(issue => {
      match issue {
        ModelFileSourceSelection(issue) | ModelFileModule(issue) =>
          InstalledLocalSubmissionIssue::Compilation(issue)
        ModelFileSource(issue) => FilePreparation(issue)
        ModelFileSourceMissing => UnsupportedProfile
      }
    })
    .bind(selected_module => {
      @client.prepare_request_model_capture_plan(
        parent,
        input,
        selected_module,
        request,
        run.compiled,
        run.definition,
        occurrence,
        graph,
        bounds.model.ledger,
        bounds.mapping.logical.max_live_value_bytes,
        bounds.identity.wire.max_bytes.to_int64(),
        bounds.input.rows.operation_entries,
        bounds.input.rows.retained_entries,
        bounds.input.rows.metadata_entries,
      )
      .map_err(issue => Managed(issue))
      .map(plan => (plan, None))
    })
  } else {
    let selected_module = @client.prepare_request_model_source_free_module(
      parent,
      input,
      request,
      run.compiled,
      run.definition,
      compilation,
      contracts,
      true,
      1,
      @installed_host.native_local_request_provider_factory(),
      component_factory~,
    ) catch {
      issue => return Err(Compilation(issue))
    }
    guard selected_module.model_local_requirements(prepared)
      is Some(requirements) else {
      return Err(PublicationUnavailable)
    }
    @client.prepare_request_model_source_free_plan(
      parent,
      input,
      selected_module,
      request,
      run.compiled,
      run.definition,
      occurrence,
      graph,
      bounds.model.ledger,
      bounds.mapping.logical.max_live_value_bytes,
      bounds.identity.wire.max_bytes.to_int64(),
      bounds.input.rows.operation_entries,
      bounds.input.rows.retained_entries,
      bounds.input.rows.metadata_entries,
    )
    .map_err(issue => Managed(issue))
    .map(plan => (plan, Some(requirements)))
  }
}

///|
fn InstalledLocalSubmission::prepare_original_model_file_entry(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  operation : @installed_host.NativeLocalStoreOperation,
  publisher : @installed_host.NativeLocalPublisherBinding,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  run : @installed_host.NativeLocalValuesRunDefinition,
) -> Result[
  (@installed_host.NativeClientRelationFileWorkEntry, Array[String]),
  InstalledLocalSubmissionIssue,
] {
  guard self.managed is Some(managed) &&
    self.file.prepared_sources() is Some(sources) else {
    return Err(Configuration)
  }
  host
  .prepare_managed_file_work_entry(
    operation,
    principal,
    connection,
    request,
    prepared,
    run.compiled,
    run.definition,
    managed,
    publisher,
    sources,
    self.file,
    work => {
      self.with_request_preparation(journal, () => {
        work().map_err(issue => RequestScope(@installed_arena.Execution(issue)))
      })
    },
    issue => FileWorkPreparation(issue),
  )

}

///|
async fn InstalledLocalSubmission::run_original_file_model_to_checkpoint(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  operation : @installed_host.NativeLocalStoreOperation,
  store : @local_store.Store,
  entry : @installed_host.NativeClientRelationFileWorkEntry,
  attempt : String,
  clock : () -> String,
  model : @client.LocalScheduledModelDriver,
  reads : @installed_host.NativeLocalModelReadOwnership,
  work : @installed_host.NativeClientMockModelWork,
  retention : @publication.PublicationContract,
  failure : () -> InstalledLocalSubmissionIssue?,
) -> Result[Unit, InstalledLocalSubmissionIssue] noraise {
  let opened = self.open_original_file_model(
    host, operation, store, entry, attempt, clock, model, reads, work, retention,
  )
  match (failure(), opened) {
    (Some(issue), _) => Err(issue)
    (None, Err(stopped)) =>
      match stopped.issue() {
        LocalExecution(ModelApprovalPending(_)) => Ok(())
        issue => Err(SourceWork(issue))
      }
    (None, Ok(_)) => Err(PublicationUnavailable)
  }
}

///|

async fn InstalledLocalSubmission::open_original_file_model(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  operation : @installed_host.NativeLocalStoreOperation,
  store : @local_store.Store,
  entry : @installed_host.NativeClientRelationFileWorkEntry,
  attempt : String,
  clock : () -> String,
  model : @client.LocalScheduledModelDriver,
  reads : @installed_host.NativeLocalModelReadOwnership,
  work : @installed_host.NativeClientMockModelWork,
  retention : @publication.PublicationContract,
  resumed~ : (@installed_host.NativeRecoveredWholeModelFiles, String)? = None,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[
  @installed_host.NativeClientRelationFileWork,
  @installed_host.NativeClientRelationFileWorkFailure,
] noraise {
  let results : @installed_host.NativeWholeModelResults = {
    scope: index => reads.scope(index),
    completed: index => reads.completions().get(index).bind(value => value),
    retention,
    retain: (task, inputs, fund) => {
      reads.retain_whole_result_inputs(task, inputs, () => {
        if !work.requires_model_output_dependencies() {
          return true
        }
        let works = [work]
        let staged = work
          .with_scheduled_model_original_read(
            operation,
            () => {
              work
              .read_model_output_dependencies_in_original_read(
                works,
                reads.completions(),
                inputs,
              )
              .map_err(issue => ModelWork(issue))
            },
            issue => StoreOperation(issue),
          )
          .bind(_ => {
            work
            .finish_model_output_dependencies_after_original_read(
              works,
              reads.completions(),
              inputs,
              fund,
            )
            .map_err(issue => ModelWork(issue))
          })
        if staged is Err(issue) {
          self.model.issue = match issue {
            ModelWork(model) => Some(model)
            _ => self.model.issue
          }
        }
        staged is Ok(_)
      })
    },
  }
  let opened = host.open_original_managed_relation_files_source_work(
    operation,
    entry,
    attempt,
    16,
    100000,
    clock,
    decision_store=Some(store),
    scheduled_model=Some(model),
    retain_model_sources=Some((sources, file) => {
      reads.retain_whole_sources(sources, file)
    }),
    model_results=Some(results),
    resumed~,
    yield_turn~,
  )
  self.file.retain_work(opened)
  opened
}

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
  let plan = original.plan
  let (providers, component_factory, components_factory) = plan.managed_provider_factories(
    () => self.model.work,
    () => self.model.reads,
    issue => if self.model.issue is None { self.model.issue = Some(issue) },
  )
  if original.source is Some(source) {
    self.file
    .prepare_original_local_file_model_module(
      parent,
      input,
      prepared,
      request,
      run.compiled,
      run.definition,
      plan.compilation,
      source,
      contracts,
      providers,
      component_factory,
      components_factory,
      readers=original.readers,
      query_contracts=original.query_contracts,
    )
    .map_err(issue => {
      if issue.submission_refusal() is Some(problem) {
        return AdoptionRefusal(problem)
      }
      match issue {
        ModelFileSourceSelection(issue) | ModelFileModule(issue) =>
          InstalledLocalSubmissionIssue::Compilation(issue)
        ModelFileSource(issue) => FilePreparation(issue)
        ModelFileInstallationCapacity(issue) =>
          SourceInstallationCapacity(issue)
        ModelFileSourceMissing => UnsupportedProfile
      }
    })
    .bind(selected_module => {
      plan
      .prepare_managed_model_plan(
        parent,
        input,
        FileModelModule(selected_module),
        request,
        run.compiled,
        run.definition,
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
      plan.compilation,
      contracts,
      true,
      providers,
      @installed_host.native_local_request_provider_factory(),
      component_factory~,
      components_factory~,
    ) catch {
      issue => {
        if issue.model_module_preparation_refusal() is Some(problem) {
          return Err(AdoptionRefusal(problem))
        }
        return Err(Compilation(issue))
      }
    }
    guard selected_module.model_local_requirements(prepared)
      is Some(requirements) else {
      return Err(PublicationUnavailable)
    }
    plan
    .prepare_managed_model_plan(
      parent,
      input,
      SourceFreeModelModule(selected_module),
      request,
      run.compiled,
      run.definition,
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
  host.prepare_managed_file_work_entry(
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
async fn InstalledLocalSubmission::run_original_file_model(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  operation : @installed_host.NativeLocalStoreOperation,
  store : @local_store.Store,
  entry : @installed_host.NativeClientRelationFileWorkEntry,
  generations : Array[String],
  terminal : (
    @installed_host.NativeLocalPublisherBinding,
    @installed_host.NativeClientSubmissionReference,
  ),
  attempt : String,
  clock : () -> String,
  model : @client.LocalScheduledModelDriver,
  reads : @installed_host.NativeLocalModelReadOwnership,
  retention : @publication.PublicationContract,
  failure : () -> InstalledLocalSubmissionIssue?,
  yield_turn : async () -> Bool noraise,
) -> Result[
  @installed_host.NativeCompletedOriginalModelWork,
  InstalledLocalSubmissionIssue,
] noraise {
  let opened = self.file.drive_original_whole_model(
    host,
    operation,
    store,
    entry,
    generations,
    attempt,
    clock,
    model,
    reads,
    self.model.work,
    retention,
    issue => if self.model.issue is None { self.model.issue = Some(issue) },
    terminal=Some(terminal),
    content_publication=Some(
      (terminal.0, stage => self.retain_publication_stage(stage)),
    ),
    yield_turn~,
  )
  match (failure(), self.model.issue, opened) {
    (
      _,
      _,
      Ok(
        @installed_host.DeferredOriginalFileModelRefusal
        | @installed_host.DeferredOriginalFileSourceRefusal(_) as completed,
      ),
    ) => Ok(completed)
    (Some(issue), _, _) => Err(issue)
    (None, Some(issue), Err(_)) => Err(ModelWork(issue))
    (None, None, Err(issue)) => Err(SourceWork(issue))
    (None, _, Ok(completed)) => Ok(completed)
  }
}

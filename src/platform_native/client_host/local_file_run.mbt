///|
/// Borrow the original adopted Site operations for the selected File task.
priv struct NativeLocalFilePlacement {
  observe : async (
    NativeClientRelationFileWork,
    NativeLocalPublisherBinding,
    Int32,
  ) -> NativeLocalFileSiteObservation? noraise
  select : (
    NativeClientRelationFileWork,
    NativeLocalPublisherBinding,
    @native_publication.NativeRunPublicationIntent,
    @native_publication.NativeRunPublicationOccurrence,
    @host.ClientCapturedTaskRunMaterials,
    Int32,
    @cost.DurationEstimate?,
    NativeLocalFileRun,
    NativeLocalFileSiteObservation,
  ) -> Result[
    @local.InstalledPlacedValuesTask?,
    @local.LocalValuesExecutionIssue,
  ]
}

///|
priv enum NativeLocalFileDispatch {
  Request(
    @host.ClientCompiledRun,
    @publication.PublicationContract,
    NativeLocalFilePlacement,
  )
  FirstWrite(
    @host.ClientLocalNodeCapturedTaskFirstWriteMaterials,
    NativeLocalFilePlacement,
  )
  Accepted(@host.ClientCapturedTaskRunMaterials, NativeLocalFilePlacement)
}

///|
pub type NativeLocalFileTransferCleanup = async () -> Bool noraise

///|
priv enum NativeLocalPendingTransferCleanup {
  Pending(NativeLocalFileTransferCleanup)
  Returning
}

///|
/// Own the original File input and its cleanup until the Local execution returns.
pub struct NativeLocalFileRun {
  mut project_site : NativeLocalSiteSources?
  priv mut project_file_selection : String?
  priv mut recovered_project_listings : NativeRecoveredProjectListings?
  priv mut declared_model_environment : @checked.CheckEnvironment?
  priv mut project_source_selection : NativeLocalProjectHttpSources?
  mut declarations : NativeLocalDeclaredFileSources?
  mut sources : NativeLocalManagedFileSources?
  priv mut compute : NativeLocalFileCompute?
  priv mut dispatch : NativeLocalFileDispatch?
  mut entry : NativeClientRelationFileWorkEntry?
  mut work : NativeClientRelationFileWork?
  mut failure : NativeClientRelationFileWorkFailure?
  mut acquisition_failure : NativeLocalSourceAcquisitionFailure?
  mut model_recovery : NativeRecoveredWholeModelFiles?
  priv mut model_content : NativeFileModelContentRun?
  mut model_terminal : Result[NativeFileModelTerminal, NativeLocalAdoptionIssue]?
  priv mut pending_placed_transfer_cleanup : NativeLocalPendingTransferCleanup?
}

///|
pub fn NativeLocalFileRun::new() -> Self {
  {
    project_site: None,
    project_file_selection: None,
    recovered_project_listings: None,
    declared_model_environment: None,
    project_source_selection: None,
    declarations: None,
    sources: None,
    compute: None,
    dispatch: None,
    entry: None,
    work: None,
    failure: None,
    acquisition_failure: None,
    model_recovery: None,
    model_content: None,
    model_terminal: None,
    pending_placed_transfer_cleanup: None,
  }
}

///|
/// Associate the Check and physical Site originals until first Run admission.
pub fn NativeLocalFileRun::retain_project_source_selection(
  self : Self,
  source : NativeLocalProjectHttpSources,
) -> Unit {
  self.project_source_selection = Some(source)
}

///|
fn NativeLocalFileRun::project_source_selection_cid(self : Self) -> String? {
  guard self.sources is Some(sources) else { return None }
  if self.project_file_selection is Some(cid) &&
    self.project_site is Some(site) &&
    project_sources_include(sources, source => {
      (site.describe)(source) is Some(_)
    }) {
    return Some(cid)
  }
  guard self.project_source_selection is Some(project) else { return None }
  if project_sources_include(sources, source_ref => {
      project.originals.any(original => {
        @rows.row_declaration_view(original.definition.declaration, source_ref)
        is Some(_)
      })
    }) {
    Some(project.selection_cid)
  } else {
    None
  }
}

///|
fn project_sources_include(
  sources : NativeLocalManagedFileSources,
  includes : (String) -> Bool,
) -> Bool {
  match sources {
    Query(values) =>
      values.any(source => {
        if source.physical is SiteRow(reference, _, _, keyed) {
          includes(reference) ||
          keyed.map(right => includes(right.source)).unwrap_or(false)
        } else {
          false
        }
      })
    WholeSet(values) =>
      values.any(source => {
        source.physical is SiteInput(reference, _, _, _) && includes(reference)
      })
  }
}

///|
pub fn NativeLocalFileRun::prepare_installation(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  installation : NativeLocalInstalledSources?,
  principal : String,
  environment : @checked.CheckEnvironment,
) -> Result[@checked.CheckEnvironment, NativeLocalFilePreparationIssue] {
  guard installation is Some(installation) else { return Ok(environment) }
  self
  .prepare_installed_declarations(
    journal,
    installation,
    principal,
    (retained, working) => {
      journal.fund_saved_result_read_metadata(retained, working)
    },
    effect_runtime=Some(runtime),
  )
  .bind(declarations => {
    match declarations {
      Some(original) => original.prepare_check_environment(environment)
      None => Ok(environment)
    }
  })
}

///|
pub fn NativeLocalFileRun::prepare_request_source_context(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  installation : NativeLocalInstalledSources?,
  principal : String,
  connection : String,
  environment : @checked.CheckEnvironment,
  checking~ : Bool = false,
  https_visibility~ : ((String, String) -> Bool)? = None,
  describe_site~ : ((String) -> NativeLocalSiteProfile?)? = None,
  registered_effect~ : NativeLocalRegisteredEffectCheck? = None,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  NativeLocalFilePreparationIssue,
] {
  self
  .prepare_installation(journal, runtime, installation, principal, environment)
  .bind(environment => {
    journal.admit_selected_mock_model_tasks(environment, principal)
  })
  .bind(environment => {
    native_local_request_source_publication(
      environment,
      self.declared_sources(),
      installed=installation,
      journal=Some(journal),
      checking=if checking {
        Some((journal, principal, connection))
      } else {
        None
      },
      https_visibility~,
      describe_site~,
      registered=registered_effect.map(effect => (effect, runtime)),
    ).map(pair => (environment, pair.0, pair.1))
  })
}

///|
/// Supplement an adopted Check with the selected Project when the installed
/// Sources are files. The same Account still controls each declaration.
pub fn NativeLocalFileRun::prepare_adopted_source_context(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  context : NativeLocalAdoptedRequestEnvironment,
  policy : NativeLocalRunPolicyBinding,
  scope : String,
  project : NativeLocalProjectFiles?,
  checking~ : Bool = false,
  https_visibility~ : ((String, String) -> Bool)? = None,
  describe_site~ : ((String) -> NativeLocalSiteProfile?)? = None,
  project_http~ : NativeLocalProjectHttpSources? = None,
  https_subject~ : NativeLocalConfiguredHttpsCheckSubject? = None,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  NativeLocalFilePreparationIssue,
] {
  let (principal, connection) = policy.subjects()
  let selected_mock = journal.original_resources.bind(resources => {
    resources.mock_project
  })
  if selected_mock is Some(original) && original.saved_only {
    return Err(OriginalUnavailable)
  }
  if context.source is None && selected_mock is Some(mock) {
    guard journal.configuration_in_original_read() is Ok(account) &&
      account.bootstrap_profile() ==
      Some(@authorization.local_mock_profile_identity()) else {
      return Err(OriginalUnavailable)
    }
    let listings = []
    let declarations = native_local_project_file_sources(
      mock.sources,
      Some(listings),
    )
    self.declarations = Some(declarations)
    let effect_runtime_cid = if mock.sources.any(source => {
        !source._retained_writes.is_empty()
      }) {
      guard runtime.runtime_bundle_cid() is Ok(cid) else {
        return Err(OriginalUnavailable)
      }
      Some(cid)
    } else {
      None
    }
    for source in mock.sources {
      match
        journal.prepare_file_installation_ports(
          source,
          principal,
          include_listings=true,
          effect_runtime_cid~,
        ) {
        Ok((listing, writes)) => {
          if listing is Some(listing) {
            listings.push(listing)
          }
          declarations.effect_writes.append(writes)
        }
        Err(Authority(issue)) => return Err(Authority(issue))
        Err(Source(issue) | Listing(issue)) => return Err(DeclarationRow(issue))
        Err(_) => return Err(Installation)
      }
    }
    return declarations
      .prepare_check_environment(context.environment)
      .bind(environment => {
        journal.admit_selected_mock_model_tasks(environment, principal)
      })
      .bind(environment => {
        native_local_request_source_publication(
          environment,
          Some(declarations),
          checking=if checking {
            Some((journal, principal, connection))
          } else {
            None
          },
        ).map(pair => (environment, pair.0, pair.1))
      })
  }
  let expected = project_http.map(original => original.selection_cid)
  let file = if context.source is None && project is Some(open_directory) {
    let selected = if checking {
      match journal.project_source_selection_in_original_read() {
        Ok(value) => value
        Err(issue) => return Err(Authority(issue))
      }
    } else {
      None
    }
    if checking &&
      expected is Some(cid) &&
      selected.map(selection => selection.selection_cid) != Some(cid) {
      return Err(Authority(CustodyLost))
    }
    let result = match selected {
      Some(selection) =>
        journal.prepare_selected_project_file_check(
          selection,
          context.environment,
          principal,
          visibility=https_visibility,
        )
      None =>
        self.prepare_project_directory(
          journal,
          context.environment,
          principal,
          scope,
          open_directory,
          visibility=https_visibility,
          expected_selection=expected,
        )
    }
    match result {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  if project_http is Some(original) {
    let base = file.map(value => value.0).unwrap_or(context.environment)
    let authored = match
      journal.prepare_project_request_http_check(
        base,
        policy,
        adopted=Some(original),
        https_subject~,
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Err(OriginalUnavailable)
      Err(issue) => return Err(Authority(issue))
    }
    self.retain_project_source_selection(original)
    return native_local_request_source_publication(
      authored.environment,
      self.declared_sources(),
      installed=context.source,
      journal=Some(journal),
      checking=if checking {
        Some((journal, principal, connection))
      } else {
        None
      },
      https_visibility~,
      describe_site~,
      project=(authored.environment, authored.prepared, authored.publication),
      project_file=file,
      registered=context.registered_effect.map(effect => (effect, runtime)),
    ).map(pair => (authored.environment, pair.0, pair.1))
  }
  if context.source is Some(installed) &&
    installed.allows_project_directory() &&
    installed.declared_file() is Some(_) &&
    project is Some(open_directory) {
    let selected = match journal.project_source_selection_in_original_read() {
      Ok(value) => value
      Err(issue) => return Err(Authority(issue))
    }
    if selected is Some(selection) {
      return self
        .prepare_installation(
          journal,
          runtime,
          context.source,
          principal,
          context.environment,
        )
        .bind(environment => {
          journal.admit_selected_mock_model_tasks(environment, principal)
        })
        .bind(environment => {
          if checking {
            self.prepare_adopted_project_file_check(
              journal,
              selection,
              environment,
              principal,
              visibility=https_visibility,
            )
          } else {
            // Declaration funding may invoke a callback. Reopen the Project
            // selected before that callback, using the same original Read.
            self
            .prepare_project_directory(
              journal,
              environment,
              principal,
              scope,
              open_directory,
              visibility=https_visibility,
              expected_selection=Some(selection.selection_cid),
            )
            .bind(prepared => {
              match prepared {
                Some(_) => Ok(prepared)
                None =>
                  self.merge_adopted_project_file_check(
                    journal,
                    environment,
                    principal,
                    https_visibility,
                    None,
                  )
              }
            })
          }
        })
        .bind(value => {
          match value {
            Some(prepared) => Ok(prepared)
            None => Err(OriginalUnavailable)
          }
        })
    }
  }
  if file is Some(prepared) {
    return Ok(prepared)
  }
  self.prepare_request_source_context(
    journal,
    runtime,
    context.source,
    principal,
    connection,
    context.environment,
    checking~,
    https_visibility~,
    describe_site~,
    registered_effect=context.registered_effect,
  )
}

///|
/// Publish already approved Project and File aliases from the same Check Read.
/// Each source retains its own View and the current Account's visibility.
pub fn NativeLocalFileRun::prepare_adopted_project_file_check(
  self : Self,
  journal : NativeLocalJournalCapture,
  selection : NativeLocalProjectSourceSelection,
  environment : @checked.CheckEnvironment,
  principal : String,
  visibility~ : ((String, String) -> Bool)? = None,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?,
  NativeLocalFilePreparationIssue,
] {
  journal
  .prepare_selected_project_file_check(
    selection,
    environment,
    principal,
    visibility~,
  )
  .bind(project => {
    self.merge_adopted_project_file_check(
      journal, environment, principal, visibility, project,
    )
  })
}

///|
fn NativeLocalFileRun::merge_adopted_project_file_check(
  self : Self,
  journal : NativeLocalJournalCapture,
  environment : @checked.CheckEnvironment,
  principal : String,
  visibility : ((String, String) -> Bool)?,
  project : (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?,
  NativeLocalFilePreparationIssue,
] {
  guard self.declared_sources() is Some(files) else { return Ok(project) }
  let environment = project.map(value => value.0).unwrap_or(environment)
  let visible = visibility.unwrap_or((_, _) => true)
  native_local_request_source_publication(
    environment,
    Some(files),
    https_visibility=Some((connection, resource) => {
      visible(connection, resource) &&
      journal.authorize_in_original_read({
        principal,
        connection,
        resource,
        operation: "read",
      })
      is Ok(@authorization.Allow(_))
    }),
    project?,
  ).map(pair => Some((environment, pair.0, pair.1)))
}

///|
pub fn NativeLocalFileRun::has_project_source_inputs(self : Self) -> Bool {
  self.project_site is Some(_) || self.project_source_selection is Some(_)
}

///|
/// Lend the Project reader selected by Check to the original Effect Request.
pub fn NativeLocalFileRun::effect_source_site(
  self : Self,
  installed : NativeLocalSiteSources?,
) -> NativeLocalSiteSources? {
  guard self.project_site is Some(project) else { return installed }
  match installed {
    Some(site) if !physical_equal(project, site) =>
      combine_native_local_site_sources([project], installed)
    _ => Some(project)
  }
}

///|
pub fn NativeLocalFileRun::selected_project_model_source(
  self : Self,
  source : NativeLocalModelSource?,
) -> String? {
  guard source is Some(SiteModelSource(site)) &&
    self.project_site is Some(original) &&
    physical_equal(original, site) else {
    return None
  }
  self.project_file_selection
}

///|
/// Keep an installed File's existing approval preimage when the same Check
/// also offers a Project. The Program still compiles against both sources.
pub fn NativeLocalFileRun::model_approval_environment(
  self : Self,
  source : NativeLocalModelSource?,
  environment : @checked.CheckEnvironment,
) -> @checked.CheckEnvironment {
  if source is Some(DeclaredModelSource(_)) {
    self.declared_model_environment.unwrap_or(environment)
  } else {
    environment
  }
}

///|
pub fn NativeLocalFileRun::prepare_declarations(
  self : Self,
  journal : NativeLocalJournalCapture,
  original : NativeLocalDeclaredFileSourceOriginal,
  principal : String,
  fund : (Int64, Int64) -> Bool,
  effect_runtime~ : NativeLocalPackagedRuntime? = None,
) -> Result[NativeLocalDeclaredFileSources, NativeLocalFilePreparationIssue] {
  let declarations = match
    journal.prepare_declared_file_sources(
      original,
      principal,
      fund,
      effect_runtime~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.declarations = Some(declarations)
  Ok(declarations)
}

///|
/// Prepare every adopted File declaration on the same Read. The declaration
/// owner checks the selected data and retains its providers as one collection.
pub fn NativeLocalFileRun::prepare_installed_declarations(
  self : Self,
  journal : NativeLocalJournalCapture,
  installation : NativeLocalInstalledSources,
  principal : String,
  fund : (Int64, Int64) -> Bool,
  effect_runtime~ : NativeLocalPackagedRuntime? = None,
) -> Result[NativeLocalDeclaredFileSources?, NativeLocalFilePreparationIssue] {
  let originals = installation.originals.filter_map(source => {
    if source is DeclaredFile(original) {
      Some(original)
    } else {
      None
    }
  })
  if originals.is_empty() {
    return Ok(None)
  }
  if !originals.all(original => journal.declared_file_source_current(original)) {
    return Err(OriginalUnavailable)
  }
  journal
  .prepare_selected_declared_file_sources(
    originals,
    principal,
    fund,
    effect_runtime~,
  )
  .map(declarations => {
    self.declarations = Some(declarations)
    Some(declarations)
  })
}

///|
pub fn NativeLocalFileRun::declared_sources(
  self : Self,
) -> NativeLocalDeclaredFileSources? {
  self.declarations
}

///|
fn NativeLocalRunPolicyBinding::original_read_account(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> @authorization.AccountDecisionMemo? {
  match self.https_write {
    Some(write) => write.authority.configured_read_account
    None => Some(capture.read_account_memo(self.host.session.configuration))
  }
}

///|
/// Borrow field visibility from the Account admitted in the current Run Read.
pub fn NativeLocalRunPolicyBinding::source_diagnostic_visibility(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> (String, String) -> Bool {
  original_read_resource_visibility(
    self.original_read_account(capture),
    self.principal,
  )
}

///|
/// Preparing a submitted Effect can bind an adopted Mapping before the
/// target read is answered. This grants no Source or Check visibility. The
/// per-member preflight still has to authorize every physical target read.
pub fn NativeLocalRunPolicyBinding::effect_preparation_visibility(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> (String, String) -> Bool {
  original_read_resource_visibility(
    self.original_read_account(capture),
    self.principal,
    preparing_effect=true,
  )
}

///|
/// The adopted Site's current declaration supplies the connection and resource
/// for the same Account visibility decision used by Check.
pub fn NativeLocalRunPolicyBinding::site_diagnostic_visibility(
  self : Self,
  capture : NativeLocalJournalCapture,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  describe : (String) -> NativeLocalSiteProfile?,
) -> (String, String, String, String) -> Bool {
  let visible = self.source_diagnostic_visibility(capture)
  (connector, resource, view, view_cid) => {
    guard publication.publishes_source_view(connector, resource, view) else {
      return false
    }
    let reference = "connector://\{connector}/\{resource}#\{view}"
    describe(reference) is Some(profile) &&
    @rows.row_declaration_view(profile.declaration, reference) is Some(selected) &&
    selected.view_cid == view_cid &&
    visible(profile.connection, selected.resource)
  }
}

///|
/// A checked Source refusal may outlive its preparation loan. The current
/// Read must still use the exact Account that observed the checked views.
pub fn NativeLocalRunPolicyBinding::site_diagnostic_visibility_current(
  self : Self,
  capture : NativeLocalJournalCapture,
  scope : String,
) -> Bool {
  guard capture.opening is JournalAcquired(host) &&
    physical_equal(host, self.host) &&
    capture.check_current_in_original_read() is Ok(_) else {
    return false
  }
  match self.https_write {
    None =>
      capture.authority_scope_cid_in_original_read(
        self.principal,
        self.connection,
      )
      is Ok(current) &&
      current == scope
    Some(write) =>
      write.matches_original_read(
        capture,
        self.principal,
        self.connection,
        scope,
      ) &&
      write.authority.configured_read_account is Some(original) &&
      write.authority.configured_https_write_account() is Some(current) &&
      original.belongs_to(current)
  }
}

///|
/// Project the visible alias wire from the same declarations, without preparing
/// another Catalog. The Request funds this projection before making the copy.
pub fn NativeLocalFileRun::file_diagnostic_publication(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  environment : @checked.CheckEnvironment,
) -> String? {
  guard self.declarations is Some(source) else { return None }
  let visible = policy.source_diagnostic_visibility(capture)
  native_local_file_source_publication_wire(
    environment,
    source.declarations,
    source.effect_writes,
    Some((declaration, resource) => {
      visible(declaration._retained_connection, resource)
    }),
  ).to_option()
}

///|
/// Prepare the compiled Source request on its original owner. Only terminal
/// serialization needs its Whole Plan passed on to adoption.
pub fn[I, Issue] NativeLocalFileRun::prepare_compiled_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  run : NativeLocalValuesRunDefinition,
  contracts : @local.ClientInstalledSequenceContracts,
  readers : NativeLocalRequestSourceReaders,
  query_contracts : () -> Result[(String, String)?, Issue],
  refuse : (NativeLocalFilePreparationIssue) -> Issue,
) -> Result[@local.ClientInstalledManagedCapturePlan?, Issue] {
  if @host.client_compiled_run_serialization(run.compiled) is Some(component) {
    return self
      .prepare_terminal_source_request(
        parent, input, prepared, request, component, contracts, readers,
      )
      .map(value => Some(value))
      .map_err(refuse)
  }
  if self.sources is Some(_) {
    return Err(refuse(InputOriginalUnavailable))
  }
  let compute = match readers.compute {
    Ok(value) => value
    Err(issue) => return Err(refuse(issue))
  }
  let contracts_wire = match query_contracts() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let dispatch_materials = match self.dispatch {
    Some(Request(compiled, definition, placement)) =>
      Some(@local.ClientCapturedTaskMaterialsSelection::{
        compiled,
        definition,
        retain: material => {
          self.dispatch = Some(FirstWrite(material, placement))
        },
      })
    _ => None
  }
  prepare_native_local_file_request_module(
    parent,
    input,
    prepared,
    request,
    readers,
    contracts,
    contracts_wire,
    original_run=(request, run.compiled, run.definition),
    dispatch_materials~,
  )
  .map(sources => {
    self.sources = Some(sources)
    self.compute = compute
    None
  })
  .map_err(refuse)
}

///|
fn NativeLocalFileRun::bind_dispatch_request(
  self : Self,
  run : NativeLocalValuesRunDefinition,
  placement : NativeLocalFilePlacement,
) -> Unit {
  if self.declarations is Some(_) {
    self.dispatch = Some(Request(run.compiled, run.definition, placement))
  }
}

///|
fn NativeLocalFileRun::dispatch_first_write(
  self : Self,
) -> @host.ClientLocalNodeCapturedTaskFirstWriteMaterials? {
  guard self.dispatch is Some(FirstWrite(original, _)) else { return None }
  Some(original)
}

///|
fn NativeLocalFileRun::finish_dispatch_admission(
  self : Self,
  accepted : Bool,
) -> Unit {
  self.dispatch = if accepted &&
    self.dispatch is Some(FirstWrite(original, placement)) {
    Some(Accepted(original.task_original(), placement))
  } else {
    None
  }
}

///|
pub struct NativeLocalFileTaskPlacement {
  observe : async (NativeClientRelationFileWork, Int32) -> Unit noraise
  select : (NativeClientRelationFileWork, Int32, @cost.DurationEstimate?) -> Result[
    @local.InstalledPlacedValuesTask?,
    @local.LocalValuesExecutionIssue,
  ]
}

///|
/// One observation stays with the original checked slot through placement.
fn NativeLocalFileRun::select_placed_task(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
) -> NativeLocalFileTaskPlacement? {
  guard self.dispatch is Some(Accepted(original, placement)) else {
    return None
  }
  let current : Ref[(Int32, NativeLocalFileSiteObservation)?] = Ref(None)
  Some({
    observe: async fn(work, task) noraise {
      current.val = (placement.observe)(work, publisher, task).map(ready => {
        (task, ready)
      })
    },
    select: (work, task, local_estimate) => {
      guard current.val is Some((seen, ready)) && seen == task else {
        return Ok(None)
      }
      current.val = None
      (placement.select)(
        work, publisher, intent, occurrence, original, task, local_estimate, self,
        ready,
      )
    },
  })
}

///|
pub fn NativeLocalFileRun::prepared_sources(
  self : Self,
) -> NativeLocalManagedFileSources? {
  self.sources
}

///|
/// Lend the selected physical inputs to a deferred start on the same plan.
pub fn NativeLocalFileRun::prepared_catalog_queries(
  self : Self,
) -> Array[@resident.ResidentPhysicalSourceInput] {
  guard self.sources is Some(Query(inputs)) else { return [] }
  let catalog = []
  for input in inputs {
    guard input.physical is CatalogQuery(selected) else { return [] }
    catalog.push(selected)
  }
  catalog
}

///|
pub fn NativeLocalFileRun::model_recovery(
  self : Self,
) -> NativeRecoveredWholeModelFiles? {
  self.model_recovery
}

///|
pub fn NativeLocalFileRun::has_work(self : Self) -> Bool {
  self.work is Some(_) || self.failure is Some(_)
}

///|
fn NativeLocalFileRun::has_entry(self : Self) -> Bool {
  self.entry is Some(_)
}

///|
fn NativeLocalFileRun::matches_unused_entry(
  self : Self,
  entry : NativeClientRelationFileWorkEntry,
) -> Bool {
  self.entry is Some(original) &&
  physical_equal(original, entry) &&
  !self.has_work()
}

///|
fn NativeLocalFileRun::retain_work(
  self : Self,
  work : Result[
    NativeClientRelationFileWork,
    NativeClientRelationFileWorkFailure,
  ],
) -> Unit {
  match work {
    Ok(value) => self.work = Some(value)
    Err(issue) => self.failure = Some(issue)
  }
}

///|
pub fn NativeLocalFileRun::cancel_unclaimed_entry(self : Self) -> Unit {
  if !self.has_work() &&
    self.entry is Some(entry) &&
    entry.cancel_unclaimed_in_original_read() {
    self.entry = None
  }
}

///|
pub fn NativeLocalFileRun::retire_model_publication(self : Self) -> Bool {
  match self.work {
    Some(work) => work.retire_model_publication()
    None => true
  }
}

///|
/// Retain the cleanup of the single outstanding placed transfer of this
/// cooperative File execution. A failed acknowledgement keeps its original
/// callback until the enclosing Request is closed again.
pub fn NativeLocalFileRun::retain_placed_transfer_cleanup(
  self : Self,
  cleanup : NativeLocalFileTransferCleanup,
) -> Bool {
  if self.pending_placed_transfer_cleanup is Some(_) {
    return false
  }
  self.pending_placed_transfer_cleanup = Some(Pending(cleanup))
  true
}

///|
fn NativeLocalFileRun::confirm_placed_transfer_return(self : Self) -> Unit {
  if self.pending_placed_transfer_cleanup is Some(Pending(_)) {
    self.pending_placed_transfer_cleanup = None
  }
}

///|
pub async fn NativeLocalFileRun::finish_placed_transfer_cleanup(
  self : Self,
) -> Bool noraise {
  let cleanup = match self.pending_placed_transfer_cleanup {
    None => return true
    Some(Pending(value)) => value
    Some(Returning) => return false
  }
  // Connection close may enter while the submitter awaits this receiver.
  self.pending_placed_transfer_cleanup = Some(Returning)
  defer (if self.pending_placed_transfer_cleanup is Some(Returning) {
    self.pending_placed_transfer_cleanup = Some(Pending(cleanup))
  })
  if !cleanup() {
    return false
  }
  self.pending_placed_transfer_cleanup = None
  true
}

///|
pub fn NativeLocalFileRun::close_work(self : Self) -> Bool {
  if self.pending_placed_transfer_cleanup is Some(_) {
    return false
  }
  if self.work is Some(work) {
    if !work.close() {
      return false
    }
    self.work = None
    retire_late_source_acquisition(self.acquisition_failure)
  }
  if self.failure is Some(failure) {
    if !failure.close() {
      return false
    }
    self.failure = None
    retire_late_source_acquisition(self.acquisition_failure)
  }
  self.sources = None
  self.compute = None
  self.dispatch = None
  self.model_recovery = None
  self.model_content = None
  true
}

///|
pub fn NativeLocalFileRun::retire_declarations(self : Self) -> Unit {
  self.project_site = None
  self.project_file_selection = None
  self.recovered_project_listings = None
  self.declared_model_environment = None
  self.project_source_selection = None
  if self.declarations is Some(declarations) {
    declarations.retire()
    self.declarations = None
  }
}

///|
fn NativeLocalFileRun::close_entry_after_original_return(self : Self) -> Bool {
  guard self.entry is Some(entry) else { return true }
  if !entry.close_after_original_return() {
    return false
  }
  self.entry = None
  true
}

///|
pub fn NativeLocalFileRun::release_returned_store(self : Self) -> Unit {
  if self.entry is Some(entry) {
    // Drop the original Store projection before the execution retirement.
    // Keep the entry for its final acknowledgement after the request returns.
    ignore(entry.close_after_original_return())
  }
}

///|
pub fn[I] NativeLocalFileRun::close_request_scope(
  self : Self,
  scope : @arena.InstalledLocalRequestScope[I],
  managed : @local.ClientInstalledManagedRun?,
  release_managed : () -> Unit,
) -> Result[Unit, @arena.InstalledLocalRequestScopeIssue] {
  self.release_returned_store()
  scope.close(after_execution=() => {
    self.close_after_execution(managed, release_managed)
  })
}

///|
pub fn NativeLocalFileRun::close_after_execution(
  self : Self,
  managed : @local.ClientInstalledManagedRun?,
  release_managed : () -> Unit,
  before_entry~ : () -> Bool = () => true,
) -> Bool {
  self.dispatch = None
  if managed is Some(original) {
    if @local.retire_installed_managed_run(original) is Err(_) {
      return false
    }
    release_managed()
  }
  before_entry() && self.close_entry_after_original_return()
}

///|
/// Retain the Model observation after the same execution and its physical
/// children return. The pending writer owns the original observation.
pub fn NativeLocalFileRun::finish_model_terminal(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.model_terminal is Some(terminal) else { return Ok(()) }
  terminal
  .bind(terminal => terminal.retain_after_file_return())
  .map(_ => self.model_terminal = None)
}

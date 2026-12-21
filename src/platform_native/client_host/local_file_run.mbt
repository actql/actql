///|
/// Own the original File input and its cleanup until the Local execution returns.
pub struct NativeLocalFileRun {
  mut project_site : NativeLocalSiteSources?
  mut declarations : NativeLocalDeclaredFileSources?
  mut sources : NativeLocalManagedFileSources?
  mut entry : NativeClientRelationFileWorkEntry?
  mut work : NativeClientRelationFileWork?
  mut failure : NativeClientRelationFileWorkFailure?
  mut acquisition_failure : NativeLocalSourceAcquisitionFailure?
  mut model_recovery : NativeRecoveredWholeModelFiles?
  mut failed_model : (() -> Result[Unit, NativeLocalAdoptionIssue])?
}

///|
pub fn NativeLocalFileRun::new() -> Self {
  {
    project_site: None,
    declarations: None,
    sources: None,
    entry: None,
    work: None,
    failure: None,
    acquisition_failure: None,
    model_recovery: None,
    failed_model: None,
  }
}

///|
pub fn NativeLocalFileRun::prepare_installation(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  installation : NativeLocalSourceInstallation?,
  principal : String,
  environment : @checked.CheckEnvironment,
) -> Result[@checked.CheckEnvironment, NativeLocalFilePreparationIssue] {
  guard installation is Some(DeclaredFile(original)) else {
    return Ok(environment)
  }
  self
  .prepare_declarations(
    journal,
    original,
    principal,
    (retained, working) => {
      journal.fund_saved_result_read_metadata(retained, working)
    },
    effect_runtime=Some(runtime),
  )
  .bind(declarations => declarations.prepare_check_environment(environment))
}

///|
pub fn NativeLocalFileRun::prepare_request_source_context(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  installation : NativeLocalSourceInstallation?,
  principal : String,
  connection : String,
  environment : @checked.CheckEnvironment,
  checking~ : Bool = false,
  https_visibility~ : ((String, String) -> Bool)? = None,
  describe_site~ : ((String) -> NativeLocalSiteProfile?)? = None,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  NativeLocalFilePreparationIssue,
] {
  if installation is Some(HttpsSite(source)) {
    let visible = if checking {
      let allowed = https_visibility.unwrap_or((connection, resource) => {
        journal.authorize_in_original_read({
          principal,
          connection,
          resource,
          operation: "read",
        })
        is Ok(@authorization.Allow(_))
      })
      Some((journal, allowed, describe_site))
    } else {
      None
    }
    return native_local_https_site_source_publication(
      environment,
      source,
      checking=visible,
    ).map(pair => (environment, pair.0, pair.1))
  }
  self
  .prepare_installation(journal, runtime, installation, principal, environment)
  .bind(environment => {
    native_local_request_source_publication(
      environment,
      self.declared_sources(),
      resident=match installation {
        Some(Resident(settings)) => Some(settings)
        _ => None
      },
      checking=if checking {
        Some((journal, principal, connection))
      } else {
        None
      },
      https_visibility~,
    ).map(pair => (environment, pair.0, pair.1))
  })
}

///|
/// Project declarations only supplement an adopted context without a Source.
/// The exact Account and the caller's HTTPS visibility still control aliases.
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
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  NativeLocalFilePreparationIssue,
] {
  let (principal, connection) = policy.subjects()
  if context.source is None && project is Some(original) {
    let visibility = https_visibility.unwrap_or(
      policy.source_diagnostic_visibility(journal),
    )
    match
      journal.prepare_project_listings(
        original,
        context.environment,
        principal,
        scope,
        visibility,
      ) {
      Ok(Some(prepared)) => {
        self.project_site = Some(prepared.site)
        return Ok(
          (
            prepared.check.environment,
            prepared.check.prepared,
            prepared.check.publication,
          ),
        )
      }
      Ok(None) => ()
      Err(_) => return Err(Environment)
    }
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
  )
}

///|
pub fn NativeLocalFileRun::has_project_listings(self : Self) -> Bool {
  self.project_site is Some(_)
}

///|
pub fn NativeLocalFileRun::source_site_ports(
  self : Self,
  selected : NativeLocalInstalledPureInputs?,
  installed : NativeLocalSiteSources?,
  stop : (() -> Unit)?,
) -> (NativeLocalSiteSources?, (() -> Unit)?) {
  guard selected is Some(Site(_)) else { return (None, None) }
  match self.project_site {
    Some(_) as original => (original, None)
    None => (installed, if installed is Some(_) { stop } else { None })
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
pub fn NativeLocalFileRun::declared_sources(
  self : Self,
) -> NativeLocalDeclaredFileSources? {
  self.declarations
}

///|
/// Lend the admitted Account for a failed File submission's diagnostic.
/// The caller persists the result only under the same current submission authority.
fn NativeLocalRunPolicyBinding::source_diagnostic_visibility(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> (String, String) -> Bool {
  let account = match self.https_write {
    Some(write) => write.authority.configured_read_account
    None => Some(capture.read_account_memo(self.host.session.configuration))
  }
  original_read_resource_visibility(account, self.principal)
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
pub fn[I] NativeLocalFileRun::prepare_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  query_contracts : (String, String)?,
  declarations~ : NativeLocalDeclaredFileSources? = None,
  site~ : NativeLocalSiteSources? = None,
) -> Result[Unit, NativeLocalFilePreparationIssue] {
  if self.sources is Some(_) {
    return Err(InputOriginalUnavailable)
  }
  let declarations = match declarations {
    Some(_) => declarations
    None => self.declarations
  }
  prepare_native_local_file_request_module(
    parent,
    input,
    prepared,
    request,
    declarations,
    contracts,
    assets,
    query_contracts,
    site~,
  ).map(sources => self.sources = Some(sources))
}

///|
pub fn NativeLocalFileRun::prepared_sources(
  self : Self,
) -> NativeLocalManagedFileSources? {
  self.sources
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
pub fn NativeLocalFileRun::matches_unused_entry(
  self : Self,
  entry : NativeClientRelationFileWorkEntry,
) -> Bool {
  self.entry is Some(original) &&
  physical_equal(original, entry) &&
  !self.has_work()
}

///|
pub fn NativeLocalFileRun::retain_work(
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
pub fn NativeLocalFileRun::close_work(self : Self) -> Bool {
  if self.work is Some(work) {
    if !work.close() {
      return false
    }
    self.work = None
  }
  if self.failure is Some(failure) {
    if !failure.close() {
      return false
    }
    self.failure = None
    retire_late_source_acquisition(self.acquisition_failure)
  }
  self.sources = None
  self.model_recovery = None
  true
}

///|
pub fn NativeLocalFileRun::retire_declarations(self : Self) -> Unit {
  self.project_site = None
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
pub fn NativeLocalFileRun::finish_failed_model(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.failed_model is Some(finish) else { return Ok(()) }
  finish().map(_ => self.failed_model = None)
}

///|
pub(all) enum NativeLocalManagedFileSources {
  Query(Array[NativeRelationFileQuerySource], NativeLocalSiteKeyedPlan?)
  WholeSet(Array[NativeRelationFileWholeSource], NativeLocalSiteKeyedPlan?)
}

///|
fn NativeLocalManagedFileSources::keyed_source(
  self : Self,
) -> NativeLocalSiteKeyedPlan? {
  match self {
    Query(_, keyed) | WholeSet(_, keyed) => keyed
  }
}

///|
fn NativeLocalRequestSourceReaders::keyed_source(
  self : Self,
  prepared : @host.PreparedClientProgram,
) -> NativeLocalSiteKeyedPlan? raise LocalFilePreparationStop {
  if self.selected is Some(model) {
    return model.keyed
  }
  match native_local_site_keyed_selection(prepared, self.catalog) {
    Ok(value) => value.map(pair => pair.0)
    Err(InstalledRun(Unsupported)) =>
      raise FilePreparationStop(AcquisitionUnsupported)
    Err(_) => raise FilePreparationStop(Selection)
  }
}

///|
/// Issued by the Host from the authenticated automatic Account selection.
pub struct NativeLocalStandardProjectAccount {
  priv original_cid : String
}

///|
pub(all) struct NativeLocalSiteSourceAuthority {
  connection : String
  account : @authorization.AdmittedAccountConfiguration?
  standard_account : NativeLocalStandardProjectAccount?
  file_locator : (String, String)?
}

///|
/// Original geometry for a response read from one declared file. This is
/// planning data. The installed reader and common Host still own the Read.
pub(all) struct NativeLocalSiteFileGeometry {
  locator : (String, String)
  read : NativeLocalSiteRead
  projected_document : Bool
}

///|
pub(all) struct NativeLocalSiteProfile {
  connection : String
  account : @authorization.AdmittedAccountConfiguration?
  standard_account : NativeLocalStandardProjectAccount?
  declaration : @rows.RowDeclaration
  provider : @execution.ExecutionCapacity?
  listing_report : @execution.ExecutionCapacity?
  installation : NativeLocalSourceInstallation?
  http_reader : @local.InstalledHttpSourceReaderFactory?
  file_geometry : NativeLocalSiteFileGeometry?
  input_limits : @rows.RowInputLimits
  transfer_bytes : Int64
  execution_bytes : Int64
}

///|
fn NativeLocalSiteProfile::source_authority(
  self : Self,
) -> NativeLocalSiteSourceAuthority {
  {
    connection: self.connection,
    account: self.account,
    standard_account: self.standard_account,
    file_locator: self.file_geometry.map(value => value.locator),
  }
}

///|
fn NativeLocalSiteProfile::query_capacity(
  self : Self,
) -> Result[@execution.ExecutionCapacity?, NativeLocalAdoptionIssue] {
  match (self.provider, self.listing_report) {
    (Some(provider), Some(report)) => {
      guard @execution.add_execution_capacity(provider, report)
        is Some(capacity) else {
        return Err(HttpSourceConfiguration(Limits))
      }
      Ok(Some(capacity))
    }
    (provider, None) => Ok(provider)
    (None, report) => Ok(report)
  }
}

///|
pub type NativeLocalSiteSources = @reader.InstalledSource[
  NativeLocalSiteProfile,
  NativeLocalSiteReadRequest,
  NativeLocalSiteReadOutcome,
  NativeLocalSiteKeyedRequest,
  NativeLocalSiteKeyedOutcome,
  @source_publication.AdoptedPublishedStoreReference,
]

///|
fn installed_site_checked_profile(
  site : NativeLocalSiteSources,
  source_ref : String,
  contract_cid : String,
) -> NativeLocalSiteProfile? {
  checked_input_view(site.describe, source_ref, contract_cid)
}

///|
fn checked_input_view(
  describe : (String) -> NativeLocalSiteProfile?,
  reference : String,
  cid : String,
) -> NativeLocalSiteProfile? {
  guard describe(reference) is Some(profile) &&
    @rows.row_declaration_view(profile.declaration, reference) is Some(view) &&
    view.view_cid == cid else {
    return None
  }
  Some(profile)
}

///|
priv enum InstalledRowOwner {
  Declaration
  Project
  Registered
}

///|
priv struct InstalledView {
  owner : InstalledRowOwner
  profile : NativeLocalSiteProfile
  port : NativeLocalSiteSources?
}

///|
/// Keep individual SDK readers until the checked contract is known. A
/// description-only recovery has no capability to start a physical read.
pub struct NativeLocalSiteInventory {
  priv candidates : Array[
    ((String) -> NativeLocalSiteProfile?, NativeLocalSiteSources?),
  ]
}

///|
pub fn combine_native_local_site_sources(
  sources : Array[NativeLocalSiteSources],
) -> NativeLocalSiteInventory? {
  if sources.is_empty() {
    return None
  }
  Some({ candidates: sources.map(port => (port.describe, Some(port))), })
}

///|
pub fn join_native_local_site_sources(
  project : NativeLocalSiteInventory?,
  installed : NativeLocalSiteInventory?,
) -> NativeLocalSiteInventory? {
  match (project, installed) {
    (Some(first), Some(second)) =>
      Some({ candidates: first.candidates + second.candidates, })
    (Some(_), None) => project
    (None, _) => installed
  }
}

///|
pub fn described_sites(
  http : Array[NativeLocalHttpSourceOriginal],
) -> NativeLocalSiteInventory {
  {
    candidates: http.map(source => {
      (reference => source.describe_source(reference), None)
    }),
  }
}

///|
fn NativeLocalSiteInventory::checked_view(
  self : Self,
  reference : String,
  cid : String,
) -> Result[InstalledView?, Unit] {
  let mut selected = None
  for (describe, port) in self.candidates {
    if checked_input_view(describe, reference, cid) is Some(profile) {
      guard selected is None else { return Err(()) }
      selected = Some({ owner: Registered, profile, port, })
    }
  }
  Ok(selected)
}

///|
priv struct NativeLocalInputCatalog {
  installed_environment : @checked.CheckEnvironment?
  project_http : NativeLocalProjectHttpSources?
  project_selection : String?
  files : NativeLocalDeclaredFileSources?
  declared : NativeLocalSiteInventory?
  project : NativeLocalSiteInventory?
  project_listings : NativeRecoveredProjectListings?
  site : NativeLocalSiteInventory?
  adopted : NativeLocalInstalledSources?
}

///|
priv struct NativeLocalInputSelection {
  view : InstalledView?
  binding : NativeLocalResidentSourceBinding?
  position : ModelApprovalSelection
}

///|
fn NativeLocalInputCatalog::resolve(
  self : Self,
  reference : String,
  cid : String,
) -> NativeLocalInputSelection? {
  let mut view = None
  for
    (owner, inventory) in [
      (InstalledRowOwner::Declaration, self.declared),
      (Project, self.project),
      (Registered, self.site),
    ] {
    guard inventory is Some(ports) else { continue }
    match ports.checked_view(reference, cid) {
      Err(_) => return None
      Ok(None) => continue
      Ok(Some(row)) => {
        // The selected REST port must describe this exact declaration.
        // An equal reference on an unrelated Site is not Project evidence.
        let origin = if owner is Registered &&
          row.profile.installation is None &&
          self.project_http is Some(http) &&
          http.originals.any(original => {
            physical_equal(
              original.describe.declaration,
              row.profile.declaration,
            )
          }) {
          guard self.project_selection == Some(http.selection_cid) else {
            return None
          }
          Project
        } else {
          owner
        }
        view = Some({ ..row, owner: origin, })
        break
      }
    }
  }
  let (position, binding) = if view is Some({ owner: Project, .. }) {
    (ProjectInput, None)
  } else {
    self.adopted
    .map(sources => {
      sources.input_position(reference, cid, view.map(row => row.profile))
    })
    .unwrap_or((MissingOriginal, None))
  }
  if view is Some({ profile: { installation: Some(_), .. }, .. }) &&
    self.adopted is Some(_) &&
    position is MissingOriginal {
    return None
  }
  Some({ view, binding, position, })
}

///|
/// Use checked Direct views only. Matching a description neither prepares a
/// physical reader nor admits an acquisition on behalf of another occurrence.
fn checked_direct_inputs_match(
  prepared : @host.PreparedClientProgram,
  matches : (
    @checked.SourceExecutionSubject,
    @planning.QuerySourceEvidenceFacts,
  ) -> Bool,
) -> Bool {
  let checked = @strategy.graph_program(@host.prepared_client_graph(prepared))
  let mut found = false
  for index in 0..<@checked.source_execution_count(checked) {
    let execution = @checked.source_execution_at(checked, index).unwrap()
    let subject = @checked.source_execution_subject(execution)
    if @checked.source_execution_kind(execution) is @checked.CarrierResponse &&
      subject.request is @sourceviews.Direct(_, _) {
      guard @planning.selected_source_evidence_facts(subject.source)
        is Some(facts) else {
        return false
      }
      if !matches(subject, facts) {
        return false
      }
      found = true
    }
  }
  found
}

///|
// A request borrows descriptions from installed connectors. No physical
// source is opened until the checked View and its contract have matched.
type NativeLocalRequestReadPort = (NativeLocalResidentSourceBinding) -> NativeLocalSelectedReader

///|
priv struct NativeLocalSelectedReader {
  max_rows : Int32
  query : (
    Int32,
    @planning.QueryRequirement,
    @planning.QueryEvidenceContracts,
    (String, String),
    String?,
  ) -> NativeLocalPlannedQuery raise LocalFilePreparationStop
  whole : (
    @host.PreparedClientProgram,
    @sourceviews.SourceAcquisition,
    @local.ClientInstalledSequenceContracts,
    @local.ClientInstalledSourceSelection?,
    Bool,
  ) -> NativeLocalPlannedWhole raise LocalFilePreparationStop
  scratch_bytes : Int64
}

///|
/// Select the checked Query and keep its quote through the same producer for Pure and
/// Effect. Only the physical binding opens a registered engine.
priv enum NativeLocalPlannedQuery {
  PlannedRowQuery(
    NativeRelationFileQuerySource,
    @local.ClientInstalledCaptureCapacity,
    Int64,
    Int64,
  )
  PlannedResidentQuery(NativeLocalRegisteredQueryPlan)
  PlannedRestoredQuery(@local.ClientInstalledCaptureCapacity)
}

///|
fn NativeLocalPlannedQuery::capacity(
  self : Self,
) -> @local.ClientInstalledCaptureCapacity {
  match self {
    PlannedRowQuery(_, capacity, _, _) | PlannedRestoredQuery(capacity) =>
      capacity
    PlannedResidentQuery(plan) => plan.decision.capacity()
  }
}

///|
fn NativeLocalPlannedQuery::bind(
  self : Self,
) -> (
  NativeRelationFileQuerySource,
  Int64,
  Int64,
  @resident.ResidentSourceInstallationDemand?,
) raise LocalFilePreparationStop {
  match self {
    PlannedRowQuery(input, _, transfer, scratch) =>
      (input, transfer, scratch, None)
    PlannedResidentQuery(plan) => {
      let (_, input, demand) = plan.bind()
      ({ input: BorrowInput(input), }, 0L, demand.scratch_bytes, Some(demand))
    }
    PlannedRestoredQuery(capacity) =>
      ({ input: RestoredQuery(capacity), }, 0L, 0L, None)
  }
}

///|
priv enum NativeLocalPlannedWhole {
  PlannedRowWhole(NativeRelationFileWholeSource, Int64, Int64)
  PlannedResidentWhole(NativeLocalRegisteredWholePlan)
}

///|
fn NativeLocalPlannedWhole::capacity(
  self : Self,
) -> @local.ClientInstalledWholeSourceCapacity {
  match self {
    PlannedRowWhole(input, _, _) => input.capacity
    PlannedResidentWhole(plan) => plan.input.capacity
  }
}

///|
fn NativeLocalPlannedWhole::bind(
  self : Self,
) -> (
  NativeRelationFileWholeSource,
  Int64,
  Int64,
  @resident.ResidentSourceInstallationDemand?,
) raise LocalFilePreparationStop {
  match self {
    PlannedRowWhole(input, transfer, scratch) =>
      (input, transfer, scratch, None)
    PlannedResidentWhole(plan) => {
      let input = native_local_file_preparation_result(plan.bind())
      (input, plan.transfer_bytes, plan.demand.scratch_bytes, Some(plan.demand))
    }
  }
}

///|
priv struct NativeRegisteredInput {
  original : NativeLocalResidentSourceSettingsOriginal
  root : Result[String?, NativeLocalAdoptionIssue]
  access : NativeRegisteredInputAccess
}

///|
priv enum NativeRegisteredInputAccess {
  OpenRegisteredSource(
    () -> Result[
      (@resident.ResidentSourcePhysical, String),
      NativeLocalFilePreparationIssue,
    ],
  )
  RestoreRegisteredSource
  InspectRegisteredSource
}

///|
pub struct NativeLocalFileCompute {
  priv settings : @native_engine.RegisteredNativeComputeSettings
  priv physical : @resident.ResidentCooperativeCompute?
}

///|
priv enum ModelReaderAccess {
  AcquireInputs(
    (NativeLocalResidentSourceSettingsOriginal) -> NativeLocalRequestReadPort,
  )
  RecoverInputs(
    @host.ClientRunSourceProgress,
    (NativeLocalResidentSourceSettingsOriginal) -> NativeLocalRequestReadPort,
  )
}

///|
priv enum NativeLocalSourcePlanningUse {
  ExecutionSourcePlanning
  RestoreSourcePlanning
  ResumeSourcePlanning(@host.ClientRunSourceProgress)
  ExplainSourcePlanning
}

///|
pub struct NativeLocalRequestSourceReaders {
  priv purpose : NativeLocalSourcePlanningUse
  priv selected : NativeLocalModelSource?
  priv catalog : NativeLocalInputCatalog
  priv engine : (NativeLocalInputSelection) -> NativeLocalSelectedReader?
  priv compute : Result[
    NativeLocalFileCompute?,
    NativeLocalFilePreparationIssue,
  ]
}

///|
/// The installation and its Journal are a single loan. A request with
/// no installed sources cannot borrow a managed root or a resident reader.
pub fn NativeLocalFileRun::request_source_readers(
  self : Self,
  installation : (NativeLocalInstalledSources, NativeLocalJournalCapture)?,
  site : NativeLocalSiteInventory?,
  declarations~ : NativeLocalDeclaredFileSources?,
  cooperative~ : ((String) -> @resident.ResidentCooperativeSourceRead)? = None,
  compute_engine~ : @decode.Cursor? = None,
  cooperative_compute~ : ((String) -> @resident.ResidentCooperativeCompute)? = None,
) -> NativeLocalRequestSourceReaders {
  let compute = match compute_engine {
    None => Ok(None)
    Some(original) =>
      try {
        let settings = native_local_registered_compute_settings(original)
        Ok(
          Some({
            settings,
            physical: cooperative_compute.map(lend => {
              lend(settings.registration)
            }),
          }),
        )
      } catch {
        NativeLocalOperatorSettingsIssue(_) =>
          Err(NativeLocalFilePreparationIssue::Installation)
      }
  }
  // Suspension ends access to the Journal. Only the physical request may
  // borrow its root, and opening remains deferred until the view matches.
  let root = if installation is Some((selected, journal)) &&
    selected.resident() is Some(_) {
    journal.managed_root_path_in_original_read()
  } else {
    Ok(None)
  }
  self
  .input_catalog(declarations, site, installation.map(pair => pair.0))
  .request_readers(
    ExecutionSourcePlanning,
    original => registered_request_reader(original, root, cooperative),
    compute~,
  )
}

///|
/// Borrow the same adopted catalog and sequence originals as Run. Explain
/// consumes only the capacities returned by the checked occurrence planner.
pub fn NativeLocalFileRun::static_source_planning(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  adopted : NativeLocalInstalledSources?,
  site : NativeLocalSiteInventory?,
) -> @local.ClientStaticSourcePlanning {
  guard runtime.installed_assets() is Ok((_, contracts)) &&
    runtime.query_contract_assets() is Ok(bodies) else {
    return StaticSourcesUnavailable
  }
  let root = if adopted is Some(original) && original.resident() is Some(_) {
    journal.managed_root_path_in_original_read()
  } else {
    Ok(None)
  }
  let readers = self
    .input_catalog(self.declared_sources(), site, adopted)
    .request_readers(ExplainSourcePlanning, original => {
      installed_engine_reader({
        original,
        root,
        access: InspectRegisteredSource,
      })
    })
  StaticInstalledSources({
    protocols: bodies,
    contracts,
    pure: readers.static_pure_source_planner(bodies, contracts),
    model: prepared => {
      let model = readers.catalog.model_inputs(prepared)
      guard model is Some(original) &&
        (
          original.project is None ||
          self.selected_project_model_source(model) is Some(_)
        ) else {
        return None
      }
      let bound = { ..readers, selected: Some(original), }
      Some({
        requirement: (subject, facts) => {
          original.requirement_for(subject, facts)
        },
        select: bound.static_pure_source_planner(bodies, contracts),
      })
    },
    effect: fn(prepared, direct) {
      NativeRegisteredEffectAcquisitions::new(prepared, direct)
      .bind_readers(readers, bodies, contracts)
      .map(original => {
        let inputs = original.file_effect_plan_inputs()
        (inputs.sources, inputs.execution_bytes)
      })
    },
  })
}

///|
fn NativeLocalRequestSourceReaders::static_pure_source_planner(
  self : Self,
  bodies : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
) -> @local.ClientStaticPureSourcePlanner {
  fn(prepared, direct, routes, protocols) {
    let sources : @local.ClientInstalledCapturePlanSources = {
      queries: [],
      whole: [],
    }
    for index, route in routes {
      try {
        match route {
          @sourceviews.QueryRoute(query) => {
            guard (protocols, bodies) is (Some(admitted), Some(originals)) else {
              return Err(ForeignOriginal)
            }
            let selected = self.plan_query_occurrence(
              prepared, direct, index, query, admitted, originals, contracts,
            )
            sources.queries.push(selected.capacity())
          }
          @sourceviews.WholeInputRoute(source) => {
            let selected = self.plan_whole_occurrence(
              prepared,
              contracts,
              direct,
              index,
              source,
              None,
              self.selected is Some(_),
            )
            sources.whole.push(selected.capacity())
          }
        }
      } catch {
        FilePreparationStop(Capacity | WholeCapacity(InsufficientCapacity)) =>
          return Err(InsufficientCapacity)
        FilePreparationStop(_) => return Err(Unsupported)
      }
    }
    Ok(sources)
  }
}

///|
/// Use the same order and View CID selection for live and saved inputs.
/// The recovery caller only lends engine descriptions without an opener.
fn NativeLocalInputCatalog::request_readers(
  catalog : Self,
  purpose : NativeLocalSourcePlanningUse,
  engine : (NativeLocalResidentSourceSettingsOriginal) -> NativeLocalRequestReadPort,
  compute~ : Result[NativeLocalFileCompute?, NativeLocalFilePreparationIssue] = Ok(
    None,
  ),
) -> NativeLocalRequestSourceReaders {
  let ports = catalog.adopted.map(selected => {
    selected.originals.map(source => source.registered_engine().map(engine))
  })
  {
    purpose,
    selected: None,
    catalog,
    engine: input => {
      guard input.position is Selected(position, _) &&
        input.binding is Some(binding) &&
        ports is Some(engines) &&
        engines.get(position) is Some(Some(port)) else {
        return None
      }
      Some(port(binding))
    },
    compute,
  }
}

///|
fn registered_request_reader(
  original : NativeLocalResidentSourceSettingsOriginal,
  root : Result[String?, NativeLocalAdoptionIssue],
  cooperative : ((String) -> @resident.ResidentCooperativeSourceRead)?,
) -> NativeLocalRequestReadPort {
  let physical = Ref(None)
  installed_engine_reader({
    original,
    root,
    access: OpenRegisteredSource(() => {
      if physical.val is Some(ready) {
        return Ok(ready)
      }
      let path = match registered_request_source_root(root) {
        Ok(path) => path
        Err(issue) => return Err(issue)
      }
      let read = cooperative.map(lend => lend(original.engine_registration()))
      resident_whole_source_physical(original.settings, read).map(port => {
        let ready = (port, path)
        physical.val = Some(ready)
        ready
      })
    }),
  })
}

///|
fn registered_request_source_root(
  root : Result[String?, NativeLocalAdoptionIssue],
) -> Result[String, NativeLocalFilePreparationIssue] {
  match root {
    Ok(Some(path)) => Ok(path)
    Ok(None) => Err(Installation)
    Err(issue) => Err(Authority(issue))
  }
}

///|
/// Resolve the selected Model binding before suspending the original Read.
/// A received occurrence borrows the description with its physical opener
/// withheld; an unopened occurrence keeps its original adopted reader.
fn NativeLocalModelSource::readers(
  self : Self,
  adopted : NativeLocalInstalledSources?,
  access : ModelReaderAccess,
) -> NativeLocalRequestSourceReaders {
  let catalog = {
    ..self.catalog,
    adopted: adopted.filter(_ => self.resident is Some(_)),
  }
  let readers = catalog.request_readers(
    match access {
      AcquireInputs(_) => ExecutionSourcePlanning
      RecoverInputs(progress, _) => ResumeSourcePlanning(progress)
    },
    match access {
      AcquireInputs(engine) | RecoverInputs(_, engine) => engine
    },
  )
  { ..readers, selected: Some(self), }
}

///|
pub fn NativeLocalFileRun::model_request_readers(
  self : Self,
  source : NativeLocalModelSource?,
  adopted : NativeLocalInstalledSources?,
  journal : NativeLocalJournalCapture,
  cooperative~ : ((String) -> @resident.ResidentCooperativeSourceRead)? = None,
) -> Result[NativeLocalRequestSourceReaders?, NativeLocalAdoptionIssue] {
  guard source is Some(binding) else { return Ok(None) }
  guard self.selected_project_model_source(source) is Some(_) ||
    binding.project is None else {
    return Err(CustodyLost)
  }
  for original in binding.inputs.values() {
    let input = original.selected
    if input.position is Selected(index, source) {
      guard adopted is Some(current) &&
        current.originals.get(index) is Some(owner) &&
        owner.original_configuration() == source.original_configuration() else {
        return Err(CustodyLost)
      }
    }
  }
  let root = if binding.resident is Some(_) {
    journal.managed_root_path_in_original_read()
  } else {
    Ok(None)
  }
  Ok(
    Some(
      binding.readers(
        adopted,
        AcquireInputs(original => {
          registered_request_reader(original, root, cooperative)
        }),
      ),
    ),
  )
}

///|
fn installed_row_reader(
  site : NativeLocalSiteSources?,
  profile : NativeLocalSiteProfile,
  source_ref : String,
  contract_cid : String,
  purpose : NativeLocalSourcePlanningUse,
) -> NativeLocalSelectedReader {
  let file_page = match profile.file_geometry {
    Some({ projected_document: true, .. }) => Some(profile.input_limits.page)
    _ => None
  }
  {
    max_rows: @local.installed_query_max_rows(profile.input_limits, file_page),
    scratch_bytes: profile.execution_bytes,
    query: (_, requirement, protocols, _, _) => {
      let declaration = profile.declaration
      let provider_capacity = native_local_file_preparation_result(
        profile.query_capacity().map_err(issue => Authority(issue)),
      )
      let reader = site.map(original => {
        match profile.file_geometry {
          Some(file) => { ..original, read: file.read, }
          None => original
        }
      })
      let selected = native_local_file_preparation_result(
        @rows.prepare_row_source(requirement, declaration).map_err(issue => {
          SelectionRow(@rows.Source(issue))
        }),
      )
      let acquisition = native_local_file_preparation_result(
        @rows.prepare_declared_row_acquisition_with_contracts(
          selected,
          declaration.connector_registration,
          protocols,
          read_limits=Some(profile.input_limits),
          file_query_page=file_page,
        ).map_err(issue => AcquisitionRow(issue)),
      )
      let capacity = (match provider_capacity {
        provider if @rows.row_acquisition_is_listing(acquisition) =>
          @local.installed_listing_row_capture_capacity(acquisition, provider)
        Some(_) =>
          @local.installed_provider_row_capture_capacity(
            acquisition, provider_capacity,
          )
        None => @local.installed_row_capture_capacity(acquisition)
      }).unwrap_or_else(() => raise FilePreparationStop(Capacity))
      PlannedRowQuery(
        {
          input: ReadRows({
            source_ref,
            authority: profile.source_authority(),
            site: reader,
            declaration,
            acquisition,
          }),
        },
        capacity,
        profile.transfer_bytes,
        profile.execution_bytes,
      )
    },
    whole: (prepared, source, contracts, selection, input_only) => {
      let source_input = @sourceviews.mode_input(
        @sourceviews.source_acquisition_mode(source),
      )
      guard profile.provider is Some(_) ||
        (
          profile.listing_report is Some(_) &&
          @environment.source_request_file_listing(
            @sourceviews.selected_contract(source_input),
          )
          is Some(_)
        ) else {
        raise FilePreparationStop(Selection)
      }
      let declaration = profile.declaration
      let provider_capacity = profile.provider
      // Restored complete inputs keep their original capacity but may
      // consume only the authenticated snapshot, never a physical reader.
      guard input_only || site is Some(_) || purpose is ExplainSourcePlanning else {
        raise FilePreparationStop(Selection)
      }
      let reader = site.map(port => {
        profile.file_geometry.map(file => file.read).unwrap_or(port.read)
      })
      let limits = profile.input_limits
      let listing_report = profile.listing_report
      let projected_document = profile.file_geometry
        is Some({ projected_document: true, .. })
      let capacity = match
        @local.prepare_installed_whole_source_capacity(
          prepared,
          source,
          declaration,
          contracts,
          limits,
          provider_capacity,
          listing_report~,
          selection~,
          input_only~,
          projected_document~,
        ) {
        Ok(value) => value
        Err(issue) => raise FilePreparationStop(WholeCapacity(issue))
      }
      let capacity = match profile.http_reader {
        Some(original) => capacity.with_adopted_http_reader(original)
        None => capacity
      }
      let input : NativeRelationFileWholeSource = {
        source_ref,
        contract_cid,
        declaration: Some(declaration),
        authority: Some(profile.source_authority()),
        capacity,
        provider: provider_capacity,
        read: reader,
      }
      PlannedRowWhole(input, profile.transfer_bytes, profile.execution_bytes)
    },
  }
}

///|
fn NativeLocalRequestSourceReaders::select_original_input(
  self : Self,
  subject : @checked.SourceExecutionSubject,
  source_ref : String,
  contract_cid : String,
) -> NativeLocalInputSelection? {
  match self.selected {
    Some(original) =>
      original
      .input(subject, source_ref, contract_cid)
      .map(bound => bound.selected)
    None => self.catalog.resolve(source_ref, contract_cid)
  }
}

///|
fn NativeLocalRequestSourceReaders::select(
  self : Self,
  subject : @checked.SourceExecutionSubject,
  source_ref : String,
  contract_cid : String,
) -> NativeLocalSelectedReader raise LocalFilePreparationStop {
  guard self.select_original_input(subject, source_ref, contract_cid)
    is Some(input) else {
    raise FilePreparationStop(Selection)
  }
  let purpose = match self.purpose {
    ResumeSourcePlanning(progress) =>
      match
        progress.observe(
          @strategy_view.DirectInput(stage=subject.stage, input=subject.input),
        ) {
        Ok(@host.Received(_)) => RestoreSourcePlanning
        Ok(@host.NotStarted) => ExecutionSourcePlanning
        _ => raise FilePreparationStop(Selection)
      }
    _ => self.purpose
  }
  let restored = purpose is RestoreSourcePlanning
  match input.view {
    Some({ port, profile, .. }) => {
      guard restored || port is Some(_) || self.purpose is ExplainSourcePlanning else {
        raise FilePreparationStop(Selection)
      }
      let physical = if restored { None } else { port }
      installed_row_reader(physical, profile, source_ref, contract_cid, purpose)
    }
    None => {
      if restored {
        guard input.position is Selected(_, adopted) &&
          input.binding is Some(binding) &&
          adopted.registered_engine() is Some(original) else {
          raise FilePreparationStop(Selection)
        }
        return installed_engine_reader({
          original,
          root: Ok(None),
          access: RestoreRegisteredSource,
        })(binding)
      }
      guard (self.engine)(input) is Some(reader) else {
        raise FilePreparationStop(Selection)
      }
      reader
    }
  }
}

///|
pub fn[I] prepare_native_local_file_request_module(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  bodies : (String, String)?,
  original_run~ : @local.ClientInstalledCaptureRun,
  terminal_content~ : @local.ClientInstalledContentProvider?,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
) -> Result[NativeLocalManagedFileSources, NativeLocalFilePreparationIssue] {
  try {
    let (selection, originals) = match
      @local.reserve_request_file_source_inputs(parent, input, request) {
      Ok(value) => value
      Err(issue) => raise FilePreparationStop(FileInputs(issue))
    }
    if originals.all(route => route is @sourceviews.WholeInputRoute(_)) {
      return prepare_native_local_whole_files_request_module(
        parent,
        input,
        prepared,
        request,
        readers,
        contracts,
        selection,
        originals,
        original_run=Some(original_run),
        terminal_content~,
        dispatch_materials~,
      )
    }
    let direct = selection.direct
    let reads = originals[:]
    guard bodies is Some((query, evidence)) else {
      raise FilePreparationStop(MissingQueryContracts)
    }
    let ((sources, capacities, transport, executing), keyed) = native_local_file_preparation_result(
      @local.collect_request_native_query_capture_inputs(
        parent,
        input,
        prepared,
        direct,
        reads,
        query,
        evidence,
        protocols => {
          let keyed = readers.keyed_source(prepared) catch {
            FilePreparationStop(issue) => return Err(issue)
          }
          let collected = collect_native_query_capture_inputs(
            prepared,
            readers,
            direct,
            protocols,
            (query, evidence),
            contracts,
            reads,
            selection=Some(selection),
          ) catch {
            FilePreparationStop(issue) => return Err(issue)
          }
          Ok(((collected, keyed), collected.1.queries))
        },
        issue => FileInputs(issue),
      ),
    )
    prepare_native_installed_capture_module(
      parent,
      input,
      prepared,
      request,
      selection,
      capacities,
      transport,
      executing,
      contracts,
      false,
      readers.compute_capability(),
      original_run=Some(original_run),
      terminal_content~,
      dispatch_materials~,
    )
    Ok(Query(sources, keyed))
  } catch {
    FilePreparationStop(issue) => Err(issue)
  }
}

///|
fn[T] native_capture_inputs_result(
  result : Result[
    T,
    @local.ClientCaptureInputIssue[NativeLocalFilePreparationIssue],
  ],
) -> T raise LocalFilePreparationStop {
  match result {
    Ok(value) => value
    Err(@local.CaptureInputRead(issue)) => raise FilePreparationStop(issue)
    Err(_) => raise FilePreparationStop(InputOriginalUnavailable)
  }
}

///|
fn NativeLocalRequestSourceReaders::plan_query_occurrence(
  self : Self,
  prepared : @host.PreparedClientProgram,
  direct : @host.ClientDirectAcquisitionOccurrences,
  occurrence : Int32,
  query : @sourceviews.QueryAcquisition,
  protocols : @planning.QueryEvidenceContracts,
  protocol_bodies : (String, String),
  contracts : @local.ClientInstalledSequenceContracts,
) -> NativeLocalPlannedQuery raise LocalFilePreparationStop {
  guard @host.client_direct_acquisition_occurrence_subject(direct, occurrence)
    is Some(subject) &&
    @planning.selected_source_evidence_facts(subject.source) is Some(facts) &&
    @host.client_direct_acquisition_binding_at(direct, occurrence)
    is Some(@host.CaptureTask(task)) else {
    raise FilePreparationStop(Selection)
  }
  let selected = self.select(
    subject,
    facts.source_ref,
    facts.source_contract_cid,
  )
  let (values, fragment, ordered) = @local.installed_sequence_bodies(contracts)
  let registered_rows : @local.ClientQueryRowBound = {
    source_ref: facts.source_ref,
    max_rows: selected.max_rows,
  }
  let requirement = native_local_file_preparation_result(
    @local.prepare_selected_local_query_occurrence_requirement(
      prepared,
      direct,
      occurrence,
      query,
      contracts,
      values,
      fragment,
      ordered,
      Some(registered_rows),
    ).map_err(issue => Requirement(issue)),
  )
  (selected.query)(task, requirement, protocols, protocol_bodies, fragment)
}

///|
// The same installed engine supplies the selection, capture quote, and
// physical input on any current Request that uses this Catalog.
fn NativeRegisteredInput::plan_query(
  self : Self,
  binding : NativeLocalResidentSourceBinding,
  requirement : @planning.QueryRequirement,
  protocols : @planning.QueryEvidenceContracts,
  protocol_bodies : (String, String),
  receive : @native_engine.RegisteredNativeQueryReceive,
) -> @native_engine.RegisteredNativeQueryDecision raise LocalFilePreparationStop {
  let root = native_local_file_preparation_result(
    registered_request_source_root(self.root),
  )
  let target : @native_engine.RegisteredNativeQueryTarget = {
    source_ref: binding.source_ref,
    source_contract_cid: binding.source_contract_cid,
    database: binding.database_in_root(root),
    memory_bytes: binding.memory_bytes,
    ledger: self.original.settings.ledger,
    schema: binding.database_schema,
    table: binding.table,
    contracts: protocol_bodies,
  }
  match
    (self.original.settings.source_engine.select_query)(
      target,
      requirement,
      protocols,
      binding.acquisition_planning,
      receive,
    ) {
    Ok(selection) => selection
    Err(Deferred) => raise FilePreparationStop(AcquisitionDeferred)
    Err(Unsupported) => raise FilePreparationStop(AcquisitionUnsupported)
    Err(InvalidContracts) => raise FilePreparationStop(MissingQueryContracts)
    Err(Selection) => raise FilePreparationStop(Selection)
  }
}

///|
priv struct NativeLocalRegisteredQueryPlan {
  port : NativeRegisteredInput
  decision : @native_engine.RegisteredNativeQueryDecision
  planning : @native_engine.RegisteredNativeQueryPlanning?
  receive : @native_engine.RegisteredNativeQueryReceive
  task : Int32
  fragment : String
  read : NativeRegisteredRead
}

///|
fn NativeLocalRegisteredQueryPlan::bind(
  self : Self,
) -> (
  @local.ClientInstalledCaptureCapacity,
  NativeBorrowedQuery,
  @resident.ResidentSourceInstallationDemand,
) raise LocalFilePreparationStop {
  let { port, decision, planning, receive, task, fragment, read, } = self
  guard port.access is OpenRegisteredSource(open) else {
    raise FilePreparationStop(Selection)
  }
  let (physical, root) = native_local_file_preparation_result(open())
  guard port.root is Ok(Some(expected_root)) && root == expected_root else {
    raise FilePreparationStop(Selection)
  }
  let (physical, source) = match decision.bind(task, physical, fragment) {
    Ok(selection) => selection
    Err(_) => raise FilePreparationStop(Selection)
  }
  let settings = port.original.settings
  let installation : NativeLocalResidentSourceInstallation = {
    original: {
      ..port.original.binding,
      source_ref: source.source_ref,
      source_contract_cid: source.source_contract_cid,
    },
    // Review evidence retains the installation's original protocol bodies.
    source: {
      ..source,
      query_contract_body: settings.query_contract_body,
      evidence_contract_body: settings.evidence_contract_body,
    },
    engine: settings.source_engine,
  }
  let capacity = decision.capacity()
  let amounts = @local.installed_capture_capacity_values(capacity)
  (
    capacity,
    { original: physical, acquire: read, installation, planning, receive, },
    {
      source_ref: source.source_ref,
      source_contract_cid: source.source_contract_cid,
      limits: source.ledger,
      retained_bytes: amounts[0],
      execution_bytes: amounts[1],
      scratch_bytes: source.memory_bytes,
    },
  )
}

///|
priv struct NativeLocalEffectBorrowedQuery {
  slot : Int32
  source_ref : String
  input : @local.ClientInstalledEffectSourceInput
  scratch_bytes : Int64
  selection : Ref[
    (
      @local.ClientInstalledCaptureCapacity,
      NativeBorrowedQuery,
      @resident.ResidentSourceInstallationDemand,
    )?,
  ]
}

///|
fn NativeLocalRequestSourceReaders::select_effect_borrowed_query(
  self : Self,
  direct : @host.ClientDirectAcquisitionOccurrences,
  occurrence : NativeEffectInputOccurrence,
  selected : NativeLocalInputSelection,
  originals : (String, String)?,
  admitted : Ref[@planning.QueryEvidenceContracts?],
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[
  NativeLocalEffectBorrowedQuery?,
  @local.ClientInstalledManagedRunIssue,
] {
  let facts = occurrence.facts
  guard (self.engine)(selected) is Some(reader) else { return Ok(None) }
  guard originals is Some(bodies) else { return Err(ForeignOriginal) }
  guard @host.client_direct_acquisition_binding_at(direct, occurrence.slot)
    is Some(@host.CaptureTask(task)) else {
    return Err(Unsupported)
  }
  let protocols = match admitted.val {
    Some(original) => original
    None => {
      let (query, evidence) = bodies
      guard @rows.admit_row_acquisition_contracts(query, evidence)
        is Ok(original) else {
        return Err(Unsupported)
      }
      admitted.val = Some(original)
      original
    }
  }
  let (_, fragment, _) = @local.installed_sequence_bodies(contracts)
  let selection = Ref(None)
  @local.prepare_installed_effect_registered_query_source_input({
    rows: { source_ref: facts.source_ref, max_rows: reader.max_rows, },
    capture: requirement => {
      if selection.val is Some((capacity, _, _)) {
        if @local.installed_selected_query_matches(capacity, requirement) {
          Some(capacity)
        } else {
          None
        }
      } else {
        let original = try {
          guard (reader.query)(task, requirement, protocols, bodies, fragment)
            is PlannedResidentQuery(plan) else {
            return None
          }
          if self.purpose is ExplainSourcePlanning {
            return Some(plan.decision.capacity())
          }
          plan.bind()
        } catch {
          FilePreparationStop(_) => return None
        }
        selection.val = Some(original)
        Some(original.0)
      }
    },
  }).map(input => {
    Some({
      slot: occurrence.slot,
      source_ref: facts.source_ref,
      input,
      scratch_bytes: reader.scratch_bytes,
      selection,
    })
  })
}

///|
fn collect_native_query_capture_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  direct : @host.ClientDirectAcquisitionOccurrences,
  protocols : @planning.QueryEvidenceContracts,
  protocol_bodies : (String, String),
  contracts : @local.ClientInstalledSequenceContracts,
  reads : ArrayView[@sourceviews.SourceAcquisitionRoute],
  selection~ : @local.ClientInstalledSourceSelection?,
) -> (
  Array[NativeRelationFileQuerySource],
  @local.ClientInstalledCapturePlanSources,
  Array[Int64],
  Array[Int64],
) raise LocalFilePreparationStop {
  let count = @host.client_direct_acquisition_occurrence_count(direct)
  guard reads.length() == count else { raise FilePreparationStop(Selection) }
  let sources : Array[NativeRelationFileQuerySource] = []
  let capacities : @local.ClientInstalledCapturePlanSources = {
    queries: [],
    whole: [],
  }
  let transport : Array[Int64] = []
  let executing : Array[Int64] = []
  let resident_demands : Array[@resident.ResidentSourceInstallationDemand] = []
  for index in 0..<count {
    guard reads.get(index) is Some(route) else {
      raise FilePreparationStop(Selection)
    }
    if route is @sourceviews.WholeInputRoute(source) {
      let planned = readers.plan_whole_occurrence(
        prepared,
        contracts,
        direct,
        index,
        source,
        selection,
        readers.selected is Some(_),
      )
      let (input, transfer, scratch, demand) = planned.bind()
      if demand is Some(original) {
        resident_demands.push(original)
      }
      sources.push({ input: SupplyRows(input), })
      capacities.whole.push(planned.capacity())
      transport.push(transfer)
      executing.push(scratch)
      continue
    }
    guard route is @sourceviews.QueryRoute(query) else {
      raise FilePreparationStop(Selection)
    }
    let planned = readers.plan_query_occurrence(
      prepared, direct, index, query, protocols, protocol_bodies, contracts,
    )
    let (input, transfer, scratch, demand) = planned.bind()
    if demand is Some(original) {
      resident_demands.push(original)
    }
    sources.push(input)
    capacities.queries.push(planned.capacity())
    transport.push(transfer)
    executing.push(scratch)
  }
  if !resident_demands.is_empty() {
    native_local_file_preparation_result(
      @resident.check_resident_source_installation_limits(resident_demands).map_err(issue => {
          ResidentInstallationCapacity(issue)
        },
      ),
    )
  }
  (sources, capacities, transport, executing)
}

///|
fn[I] prepare_native_installed_capture_module(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  selection : @local.ClientInstalledSourceSelection,
  sources : @local.ClientInstalledCapturePlanSources,
  transport : Array[Int64],
  scratch : Array[Int64],
  contracts : @local.ClientInstalledSequenceContracts,
  whole : Bool,
  compute_engine : @connector.CapabilityDescription?,
  original_run~ : @local.ClientInstalledCaptureRun?,
  terminal_content~ : @local.ClientInstalledContentProvider?,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
) -> Unit raise LocalFilePreparationStop {
  let (values, fragment, ordered) = @local.installed_sequence_bodies(contracts)
  @local.prepare_request_installed_capture_inventory(
    parent,
    input,
    prepared,
    request,
    contracts,
    values,
    fragment,
    ordered,
    selection,
    () => Ok((sources, transport, scratch)),
    manifests=native_local_request_compilation_manifests(),
    retained_output=false,
    provider_factory=native_local_request_provider_factory(),
    original_run~,
    terminal_content~,
    dispatch_materials~,
    compute_engine~,
  ) catch {
    issue => raise FilePreparationStop(Capture(whole, issue))
  }
}

///|
// The declaration owner retains the issuer. The eventual Work retains the
// physical Read and cannot select a listing once its issuer has retired.
pub fn native_local_file_listing(
  listings : Array[LocalProjectMockFileSource]?,
  connector : String,
  resource : String,
) -> (
  LocalProjectMockSourceDeclaration,
  @row_file.NativeRelationFileListingProvider,
  LocalProjectMockFileBinding,
)? {
  guard listings is Some(sources) else { return None }
  for source in sources {
    let declaration = source._retained_original
    if declaration._retained_connection == connector &&
      source.references.known is Some(_) {
      for (provider, binding) in source._retained_listings {
        if binding.listing.resource == resource {
          return Some((declaration, provider, binding))
        }
      }
    }
  }
  None
}

///|
// The complete-input branch is selected from the SAME checked Request before
// Query construction. Preserve each original stage/input; no task/index
// equality, Query failure fallback, Source reparse or new permission exists.
pub fn[I] prepare_native_local_whole_files_request_module(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  selection : @local.ClientInstalledSourceSelection,
  originals : Array[@sourceviews.SourceAcquisitionRoute],
  original_run~ : @local.ClientInstalledCaptureRun? = None,
  terminal_content~ : @local.ClientInstalledContentProvider?,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
) -> Result[NativeLocalManagedFileSources, NativeLocalFilePreparationIssue] {
  try {
    let ((sources, capacities, transport, executing), keyed) = native_capture_inputs_result(
      @local.collect_request_native_capture_inputs(parent, input, prepared, () => {
        Ok(
          (
            native_local_whole_file_inputs(
              prepared,
              readers,
              contracts,
              selection.direct,
              originals,
              whole=@local.selected_whole_source_route,
              selection=Some(selection),
            ),
            readers.keyed_source(prepared),
          ),
        ) catch {
          FilePreparationStop(issue) => Err(issue)
        }
      }),
    )
    prepare_native_installed_capture_module(
      parent,
      input,
      prepared,
      request,
      selection,
      { queries: [], whole: capacities, },
      transport,
      executing,
      contracts,
      true,
      readers.compute_capability(),
      original_run~,
      terminal_content~,
      dispatch_materials~,
    )
    Ok(WholeSet(sources, keyed))
  } catch {
    FilePreparationStop(issue) => Err(issue)
  }
}

///|
fn NativeLocalRequestSourceReaders::compute_capability(
  self : Self,
) -> @connector.CapabilityDescription? {
  self.compute
  .to_option()
  .bind(value => value)
  .bind(compute => {
    @native_engine.installed_compute_engine_capability(
      compute.settings.registration,
    )
  })
}

///|
// Both File plans use the original Request's quoted Source vectors and the
// same Project locators. The caller owns their one later Plan constructor.
fn NativeLocalRequestSourceReaders::plan_whole_occurrence(
  self : Self,
  prepared : @host.PreparedClientProgram,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  index : Int32,
  source : @sourceviews.SourceAcquisition,
  selection : @local.ClientInstalledSourceSelection?,
  input_only : Bool,
) -> NativeLocalPlannedWhole raise LocalFilePreparationStop {
  guard @host.client_direct_acquisition_occurrence_at(direct, index)
    is Some((stage, source_index, _)) &&
    @host.client_source_acquisition_matches_program(
      prepared, stage, source_index, source,
    ) &&
    @host.client_direct_acquisition_occurrence_subject(direct, index)
    is Some(subject) &&
    @planning.source_acquisition_evidence_facts(source) is Some(facts) else {
    raise FilePreparationStop(Selection)
  }
  let selected = self.select(
    subject,
    facts.source_ref,
    facts.source_contract_cid,
  )
  (selected.whole)(prepared, source, contracts, selection, input_only)
}

///|
fn[Route] native_local_whole_file_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[Route],
  whole~ : (Route) -> @sourceviews.SourceAcquisition?,
  selection~ : @local.ClientInstalledSourceSelection? = None,
  input_only~ : Bool = false,
) -> (
  Array[NativeRelationFileWholeSource],
  Array[@local.ClientInstalledWholeSourceCapacity],
  Array[Int64],
  Array[Int64],
) raise LocalFilePreparationStop {
  let sources : Array[NativeRelationFileWholeSource] = []
  let capacities : Array[@local.ClientInstalledWholeSourceCapacity] = []
  let transport : Array[Int64] = []
  let executing : Array[Int64] = []
  let demands = []
  for index in 0..<originals.length() {
    guard whole(originals[index]) is Some(source) else {
      raise FilePreparationStop(Selection)
    }
    let planned = readers.plan_whole_occurrence(
      prepared, contracts, direct, index, source, selection, input_only,
    )
    let (input, transfer, scratch, demand) = planned.bind()
    if demand is Some(original) {
      demands.push(original)
    }
    sources.push(input)
    capacities.push(planned.capacity())
    transport.push(transfer)
    executing.push(scratch)
  }
  if !demands.is_empty() {
    native_local_file_preparation_result(
      @resident.check_resident_source_installation_limits(demands).map_err(issue => {
        ResidentInstallationCapacity(issue)
      }),
    )
  }
  (sources, capacities, transport, executing)
}

///|
/// Captured Whole consumers own the direct inputs only. Use the installed
/// selection before binding them, so a required Keyed port cannot vanish.
fn[Route] native_local_captured_whole_file_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[Route],
  whole~ : (Route) -> @sourceviews.SourceAcquisition?,
  selection~ : @local.ClientInstalledSourceSelection?,
  input_only~ : Bool,
) -> (
  NativeLocalManagedFileSources,
  Array[@local.ClientInstalledWholeSourceCapacity],
  Array[Int64],
  Array[Int64],
) raise LocalFilePreparationStop {
  let keyed = readers.keyed_source(prepared)
  let (sources, capacities, transport, executing) = native_local_whole_file_inputs(
    prepared,
    readers,
    contracts,
    direct,
    originals,
    whole~,
    selection~,
    input_only~,
  )
  (WholeSet(sources, keyed), capacities, transport, executing)
}

///|
/// Task order can differ from declaration order. Borrow the checked subject
/// itself, never the first equal reference of a different occurrence.
fn NativeLocalModelSource::input(
  self : Self,
  subject : @checked.SourceExecutionSubject,
  reference : String,
  contract_cid : String,
) -> NativeModelInputOriginal? {
  guard self.inputs.get((subject.stage, subject.input)) is Some(original) &&
    physical_equal(original.subject, subject) &&
    original.reference == reference &&
    original.contract_cid == contract_cid else {
    return None
  }
  Some(original)
}

///|
fn NativeLocalModelSource::requirement_for(
  self : Self,
  subject : @checked.SourceExecutionSubject,
  facts : @planning.QuerySourceEvidenceFacts,
) -> @local.ModelSourceRequirement? {
  self
  .input(subject, facts.source_ref, facts.source_contract_cid)
  .map(_ => @local.CheckedRoute)
}

///|
fn NativeLocalInputCatalog::recovered_model_inputs(
  self : Self,
  prepared : @host.PreparedClientProgram,
) -> Result[NativeLocalModelSource, NativeInstalledWholeModelResumeIssue] {
  guard self.model_inputs(prepared) is Some(binding) &&
    (self.project_selection is None || binding.project is Some(_)) else {
    return Err(WholeModelFile(RecoveredFileSelection))
  }
  Ok(binding)
}

///|
fn NativeLocalModelSource::recovery_readers(
  self : Self,
  progress : @host.ClientRunSourceProgress,
  root : Result[String?, NativeLocalAdoptionIssue],
) -> NativeLocalRequestSourceReaders {
  self.readers(
    self.catalog.adopted,
    RecoverInputs(progress, original => {
      registered_request_reader(original, root, None)
    }),
  )
}

///|
fn collect_native_local_whole_model_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisitionRoute],
) -> Result[
  (
    NativeLocalManagedFileSources,
    Array[@local.ClientInstalledWholeSourceCapacity],
    Array[Int64],
    Array[Int64],
  ),
  NativeLocalFilePreparationIssue,
] {
  Ok(
    native_local_captured_whole_file_inputs(
      prepared,
      readers,
      contracts,
      direct,
      originals,
      whole=route => {
        match route {
          @sourceviews.WholeInputRoute(source) => Some(source)
          _ => None
        }
      },
      selection=None,
      input_only=true,
    ),
  ) catch {
    FilePreparationStop(issue) => Err(issue)
  }
}

///|
/// Keep the accepted Site and Read policy while lending the acquisition
/// already retained by the original Model compilation.
fn bind_native_model_lookup_acquisition(
  sources : NativeLocalManagedFileSources,
  compilation : @host.ClientTaskCompilation,
  listings : NativeLocalListingOrigins,
) -> Result[NativeLocalManagedFileSources, NativeLocalFilePreparationIssue] {
  let selected = sources.keyed_source()
  let mut original = None
  for graph in compilation.infers {
    guard @host.client_infer_plan_native_keyed_acquisition(graph)
      is Some(acquisition) else {
      continue
    }
    guard selected is Some(adopted) &&
      physical_equal(
        @host.client_keyed_acquisition_check(acquisition),
        @host.client_keyed_acquisition_check(adopted.acquisition),
      ) &&
      @host.client_infer_plan_native_keyed_read_profile(graph) is Some(profile) &&
      native_local_keyed_model_profile(graph.occurrence, listings)
      is Ok(Some(current)) &&
      @rows.row_declaration_file_read_profile(
        adopted.declaration,
        adopted.source,
      )
      is Some(read_profile) &&
      @publication.publication_contract_identity(profile) ==
      @publication.publication_contract_identity(current) &&
      @publication.publication_contract_identity(current) ==
      @publication.publication_contract_identity(read_profile) else {
      return Err(Selection)
    }
    if original is None {
      original = Some({ ..adopted, acquisition, })
    }
  }
  match (selected, original) {
    (None, None) => Ok(sources)
    (Some(_), Some(_)) =>
      Ok(
        match sources {
          Query(inputs, _) => Query(inputs, original)
          WholeSet(inputs, _) => WholeSet(inputs, original)
        },
      )
    _ => Err(Selection)
  }
}

///|
pub(all) enum NativeLocalFileModelPreparationIssue {
  ModelFileSourceSelection(@local.ClientRequestProgramPlanIssue)
  ModelFileSourceMissing
  ModelFileSource(NativeLocalFilePreparationIssue)
  ModelFileInstallationCapacity(@resources.LedgerIssue)
  ModelFileModule(@local.ClientRequestProgramPlanIssue)
}

///|
/// Bind the selected inputs and Model to the original capture module.
pub fn[I] NativeLocalFileRun::prepare_original_local_file_model_module(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @host.ClientTaskCompilation,
  source : NativeLocalModelSource,
  contracts : @local.ClientInstalledSequenceContracts,
  components_factory : @local.InstalledModelComponentFactory,
  readers~ : NativeLocalRequestSourceReaders?,
  query_contracts~ : (String, String)?,
) -> Result[
  @local.ClientInstalledManagedCapturePlan,
  NativeLocalFileModelPreparationIssue,
] {
  if self.sources is Some(_) {
    return Err(ModelFileSource(InputOriginalUnavailable))
  }
  let direct = @local.reserve_request_model_file_source_inputs(
    parent,
    input,
    request,
    requirement_for=(subject, facts) => source.requirement_for(subject, facts),
  ) catch {
    issue => return Err(ModelFileSourceSelection(issue))
  }
  let (occurrences, originals, has_query) = direct
  if originals.length() !=
    @host.client_direct_acquisition_occurrence_count(occurrences) {
    return Err(ModelFileSourceMissing)
  }
  guard readers is Some(readers) else { return Err(ModelFileSourceMissing) }
  let material = if has_query {
    guard query_contracts is Some((query, evidence)) else {
      return Err(ModelFileSource(MissingQueryContracts))
    }
    let reads = originals[:]
    @local.collect_request_native_query_capture_inputs(
      parent,
      input,
      prepared,
      occurrences,
      reads,
      query,
      evidence,
      protocols => {
        let (sources, capacities, transport, executing) = collect_native_query_capture_inputs(
          prepared,
          readers,
          occurrences,
          protocols,
          (query, evidence),
          contracts,
          reads,
          selection=None,
        ) catch {
          FilePreparationStop(issue) => return Err(issue)
        }
        let keyed = readers.keyed_source(prepared) catch {
          FilePreparationStop(issue) => return Err(issue)
        }
        // The borrowed resident plan has no accounted Row capture to lend to
        // a keyed request. Keep the original preparation refusal in that case.
        if keyed is Some(_) &&
          !sources.any(source => source.input is ReadRows(_)) {
          return Err(AcquisitionUnsupported)
        }
        Ok(
          (
            (Query(sources, keyed), capacities, transport, executing),
            capacities.queries,
          ),
        )
      },
      issue => FileInputs(issue),
    )
  } else {
    collect_native_local_whole_model_inputs(
      prepared, readers, contracts, occurrences, originals,
    ).map(value => {
      let (sources, whole, transport, executing) = value
      (sources, { queries: [], whole, }, transport, executing)
    })
  }
  material
  .map_err(issue => {
    match issue {
      ResidentInstallationCapacity(cause) =>
        ModelFileInstallationCapacity(cause)
      _ => ModelFileSource(issue)
    }
  })
  .bind(material => {
    let (sources, capacities, transport, executing) = material
    let sources = match
      bind_native_model_lookup_acquisition(
        sources,
        compilation,
        self.model_listing_origins(None),
      ) {
      Ok(value) => value
      Err(issue) => return Err(ModelFileSource(issue))
    }
    let content = native_scheduled_model_content(compiled, compilation)
    try {
      let captured_module = @local.prepare_request_model_capture_module(
        parent,
        input,
        request,
        compiled,
        definition,
        compilation,
        capacities,
        transport,
        executing,
        contracts,
        true,
        0,
        native_local_request_provider_factory(),
        components_factory~,
        terminal_content=content.map(run => run.ports()),
      )
      self.sources = Some(sources)
      self.model_content = content
      Ok(captured_module)
    } catch {
      issue => Err(ModelFileModule(issue))
    }
  })
}

///|
/// Select the same Content holder as a captured Model before admitting its
/// checked module. Values use only the existing scheduler and its Ledger.
pub fn[I] NativeLocalFileRun::prepare_original_local_values_model_module(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @host.ClientTaskCompilation,
  contracts : @local.ClientInstalledSequenceContracts,
  components_factory : @local.InstalledModelComponentFactory,
) -> @local.ClientInstalledManagedSourceFreePreparation raise @local.ClientRequestProgramPlanIssue {
  let content = native_scheduled_model_content(compiled, compilation)
  let selected = @local.prepare_request_model_source_free_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    contracts,
    true,
    0,
    native_local_request_provider_factory(),
    components_factory~,
    terminal_content=content.map(run => run.ports()),
  )
  self.model_content = content
  selected
}

///|
fn NativeLocalFileRun::input_catalog(
  self : Self,
  files : NativeLocalDeclaredFileSources?,
  site : NativeLocalSiteInventory?,
  adopted : NativeLocalInstalledSources?,
) -> NativeLocalInputCatalog {
  {
    files,
    declared: files.bind(source => source.declared_inventory()),
    project_http: self.project_source_selection,
    installed_environment: self.installed_model_environment,
    project_selection: self.selected_project_cid(),
    project: self.project_site,
    project_listings: self.recovered_project_listings,
    site,
    adopted,
  }
}

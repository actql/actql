///|
// Closed caller selection only. Neither variant owns a physical child or
// grants Source access. Its original managed Plan/read will consume it later.
pub(all) enum LocalProjectMockEffectReader {
  Rows(LocalProjectMockRowBinding)
  Files(LocalProjectMockFileSource, @row_file.NativeRelationFileListingProvider)
}

///|
pub(all) struct LocalProjectMockEffectSourceInput {
  _retained_slot : Int32
  _retained_coordinates : (Int32, Int32, Int32)
  _retained_resource : String
  _retained_source : LocalProjectMockSourceDeclaration
  _retained_input : @local.ClientInstalledEffectSourceInput
  _retained_profile : NativeLocalSiteProfile
  _retained_reader : LocalProjectMockEffectReader
  _retained_site : NativeLocalSiteSources
}

///|
fn native_local_effect_source_managed_issue(
  issue : @host.ClientDirectAcquisitionOccurrenceIssue,
) -> @local.ClientInstalledManagedRunIssue {
  match issue {
    WorkLimit => InsufficientCapacity
    InvalidLimits
    | ForeignRequest
    | UnsupportedShape
    | DuplicateCapture
    | MissingCapture => ForeignOriginal
  }
}

///|
fn effect_source_occurrences(
  prepared : @host.PreparedClientEffectComputation,
) -> Result[
  @host.ClientDirectAcquisitionOccurrences,
  @host.ClientDirectAcquisitionOccurrenceIssue,
] {
  @host.select_client_effect_direct_acquisition_occurrences(
    prepared,
    @host.client_standard_effect_computation_limits().effects.max_work,
  )
}

///|
priv struct NativeEffectInputOccurrence {
  slot : Int32
  coordinates : (Int32, Int32, Int32)
  subject : @checked.SourceExecutionSubject
  facts : @planning.QuerySourceEvidenceFacts
}

///|
fn native_effect_input_occurrence(
  occurrences : @host.ClientDirectAcquisitionOccurrences,
  slot : Int32,
) -> NativeEffectInputOccurrence? {
  guard @host.client_direct_acquisition_occurrence_at(occurrences, slot)
    is Some(coordinates) &&
    @host.client_direct_acquisition_occurrence_subject(occurrences, slot)
    is Some(subject) &&
    @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
    return None
  }
  Some({ slot, coordinates, subject, facts, })
}

///|
fn prepare_file_effect_view(
  occurrence : NativeEffectInputOccurrence,
  declarations : Array[LocalProjectMockSourceDeclaration],
  listings : Array[LocalProjectMockFileSource]?,
  site : NativeLocalSiteSources,
  profile : NativeLocalSiteProfile,
) -> Result[
  LocalProjectMockEffectSourceInput,
  @local.ClientInstalledManagedRunIssue,
] {
  let facts = occurrence.facts
  guard declarations
    .iter()
    .find_first(source => {
      physical_equal(source._retained_declaration, profile.declaration)
    })
    is Some(source) &&
    @rows.row_declaration_view(profile.declaration, facts.source_ref)
    is Some(view) else {
    return Err(ForeignOriginal)
  }
  // The installed Plan chooses the Query or Whole constructor for this input.
  let reader = match
    source._retained_rows
    .iter()
    .find_first(row => row.view.source_ref == facts.source_ref) {
    Some(row) => Rows(row)
    None => {
      guard listings is Some(files) &&
        files
        .iter()
        .find_first(file => physical_equal(file._retained_original, source))
        is Some(file) &&
        file._retained_listings
        .iter()
        .find_first(pair => pair.1.listing.resource == view.resource)
        is Some((provider, _)) else {
        return Err(ForeignOriginal)
      }
      Files(file, provider)
    }
  }
  guard profile.file_geometry is Some(file) &&
    profile.provider is Some(provider) &&
    @local.prepare_installed_effect_row_source_input(
      profile.declaration,
      RowProviderCapacity(provider),
      input_limits=Some(profile.input_limits),
      projected_document=file.projected_document,
    )
    is Ok(input) else {
    return Err(ForeignOriginal)
  }
  Ok({
    _retained_slot: occurrence.slot,
    _retained_coordinates: occurrence.coordinates,
    _retained_resource: view.resource,
    _retained_source: source,
    _retained_input: input,
    _retained_profile: profile,
    _retained_reader: reader,
    _retained_site: { ..site, read: file.read, },
  })
}

///|
pub(all) suberror NativeLocalFileEffectAcquisitionIssue {
  Advance(@row_file.NativeRelationFileIssue)
  InputUnavailable
  SiteRefused(NativeLocalSourceReadFailure)
  KeyedSource(NativeClientSourceWorkIssue)
  CatalogRefused(@resident.ResidentSourceComputeIssue)
}

///|
pub(all) enum NativeLocalFileEffectSourceOriginal {
  WholeEffectInput(@sourceviews.SourceAcquisition, @rows.RowInputAcquisition)
  QueryEffectInput(@rows.RowAcquisition, @rows.RowInputLimits)
  BorrowedQueryEffectInput(
    @resident.ResidentOpenedSourceInput,
    @planning.QueryRequirement,
  )
}

///|
pub struct NativeLocalEffectSiteSource {
  priv port : NativeLocalSiteSources?
  slot : Int32
  source_ref : String
  resource : String
  profile : NativeLocalSiteProfile
  input : @local.ClientInstalledEffectSourceInput
  coordinates : (Int32, Int32, Int32)
}

///|
fn select_native_local_effect_site_source(
  occurrence : NativeEffectInputOccurrence,
  selected : NativeLocalSiteProfile?,
  port : NativeLocalSiteSources?,
) -> Result[NativeLocalEffectSiteSource, @local.ClientInstalledManagedRunIssue] {
  let facts = occurrence.facts
  let (stage, ordinal, _) = occurrence.coordinates
  guard selected is Some(profile) &&
    @rows.row_declaration_view(profile.declaration, facts.source_ref)
    is Some(view) &&
    view.view_cid == facts.source_contract_cid else {
    return Err(SourceInputUnavailable(stage, ordinal))
  }
  let capacity = match profile.query_capacity() {
    Ok(capacity) => capacity
    Err(_) => return Err(InsufficientCapacity)
  }
  let row_capacity : @local.ClientInstalledEffectRowCapacity = match capacity {
    None => NoRowCapacity
    Some(report) if profile.provider is None &&
      profile.listing_report is Some(_) => SiteListingReportCapacity(report)
    Some(provider) => RowProviderCapacity(provider)
  }
  @local.prepare_installed_effect_row_source_input(
    profile.declaration,
    row_capacity,
    input_limits=Some(profile.input_limits),
    projected_document=profile.file_geometry
      is Some({ projected_document: true, .. }),
  ).map(input => {
    port,
    slot: occurrence.slot,
    source_ref: facts.source_ref,
    resource: view.resource,
    profile,
    input: match profile.http_reader {
      Some(reader) => input.with_adopted_http_reader(reader)
      None => input
    },
    coordinates: occurrence.coordinates,
  })
}

///|
priv enum NativeRegisteredEffectInput {
  DeclaredFile(LocalProjectMockEffectSourceInput)
  ResidentQuery(NativeLocalEffectBorrowedQuery)
  SiteRows(NativeLocalEffectSiteSource)
}

///|
/// The original checked inputs, selected before Model or Effect preparation.
/// Both capture and cold recovery consume the same installed View selection.
pub struct NativeRegisteredEffectInputs {
  priv installed_environment : @checked.CheckEnvironment?
  priv project_selection : String?
  priv project_listings : NativeRecoveredProjectListings?
  priv sites : NativeLocalSiteInventory?
  priv store_lookup : Result[
    NativeLocalSiteKeyedPlan?,
    @local.ClientInstalledManagedRunIssue,
  ]
  priv prepared : @host.PreparedClientEffectComputation
  priv protocols : (String, String)?
  priv direct : @host.ClientDirectAcquisitionOccurrences?
  priv ordered : Array[(NativeRegisteredEffectInput, ModelApprovalSelection)]
}

///|
pub fn NativeRegisteredEffectInputs::files(
  self : Self,
) -> Array[LocalProjectMockEffectSourceInput] {
  self.ordered.filter_map(selected => {
    match selected.0 {
      DeclaredFile(file) => Some(file)
      _ => None
    }
  })
}

///|
fn NativeRegisteredEffectInputs::site_rows(
  self : Self,
) -> Array[NativeLocalEffectSiteSource] {
  self.ordered.filter_map(selected => {
    match selected.0 {
      SiteRows(row) => Some(row)
      _ => None
    }
  })
}

///|
fn NativeRegisteredEffectInputs::catalog(
  self : Self,
) -> Array[NativeLocalEffectBorrowedQuery] {
  self.ordered.filter_map(selected => {
    match selected.0 {
      ResidentQuery(query) => Some(query)
      _ => None
    }
  })
}

///|
/// Complete an empty selection without borrowing readers or protocols.
pub(all) enum NativeRegisteredEffectSelection {
  NoAcquisitions(NativeRegisteredEffectInputs)
  Acquisitions(NativeRegisteredEffectAcquisitions)
}

///|
/// The nonempty occurrence inventory belongs to one original preparation.
pub struct NativeRegisteredEffectAcquisitions {
  priv prepared : @host.PreparedClientEffectComputation
  priv direct : @host.ClientDirectAcquisitionOccurrences
  priv store_lookup : Result[
    @host.ClientKeyedAcquisition?,
    @host.ClientKeyedAcquisitionIssue,
  ]
}

///|
pub(all) enum NativeLocalRegisteredEffectSelectionIssue {
  SourceOccurrence(@host.ClientDirectAcquisitionOccurrenceIssue)
  OriginalProtocols
}

///|
pub fn NativeLocalRegisteredEffectSelectionIssue::managed_issue(
  self : Self,
) -> @local.ClientInstalledManagedRunIssue {
  match self {
    SourceOccurrence(issue) => native_local_effect_source_managed_issue(issue)
    OriginalProtocols => Unsupported
  }
}

///|
pub fn select_native_local_registered_effect_inputs(
  prepared : @host.PreparedClientEffectComputation,
) -> Result[
  NativeRegisteredEffectSelection,
  NativeLocalRegisteredEffectSelectionIssue,
] {
  let direct = match effect_source_occurrences(prepared) {
    Ok(value) => value
    Err(issue) => return Err(SourceOccurrence(issue))
  }
  let selected = NativeRegisteredEffectAcquisitions::new(prepared, direct)
  if @host.client_direct_acquisition_occurrence_count(direct) == 0 &&
    selected.store_lookup is Ok(None) {
    return Ok(
      NoAcquisitions({
        prepared,
        protocols: None,
        direct: None,
        ordered: [],
        installed_environment: None,
        project_selection: None,
        project_listings: None,
        sites: None,
        store_lookup: Ok(None),
      }),
    )
  }
  Ok(Acquisitions(selected))
}

///|
fn NativeRegisteredEffectAcquisitions::new(
  prepared : @host.PreparedClientEffectComputation,
  direct : @host.ClientDirectAcquisitionOccurrences,
) -> Self {
  let store_lookup = if @host.prepared_client_effect_infer_count(prepared)
    is Some(0) &&
    @host.prepared_client_effect_published_store_selected(prepared) {
    @host.select_client_effect_single_keyed_acquisition(prepared)
  } else {
    Ok(None)
  }
  { prepared, direct, store_lookup, }
}

///|
/// Borrow Runtime protocols before yielding the original Read to the Request.
pub fn NativeRegisteredEffectAcquisitions::query_protocols_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
) -> Result[(String, String)?, NativeLocalRegisteredEffectSelectionIssue] {
  if @host.client_direct_acquisition_occurrence_count(self.direct) == 0 {
    Ok(None)
  } else {
    runtime.query_contract_assets().map_err(_ => OriginalProtocols)
  }
}

///|
pub fn NativeRegisteredEffectAcquisitions::bind_readers(
  self : Self,
  readers : NativeLocalRequestSourceReaders,
  bodies : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[NativeRegisteredEffectInputs, @local.ClientInstalledManagedRunIssue] {
  let direct = self.direct
  let prepared = self.prepared
  readers
  .registered_effect_rows(direct, bodies, contracts)
  .map(ordered => {
    let (project_selection, sites) = readers.catalog.effect_sites(ordered)
    // The right Source is independent of how the Direct inputs were adopted.
    // Retain only its selected plan, not the inventory from the original Read.
    let store_lookup : Result[
      NativeLocalSiteKeyedPlan?,
      @local.ClientInstalledManagedRunIssue,
    ] = match self.store_lookup {
      Ok(Some(acquisition)) =>
        readers.catalog
        .keyed_plan(acquisition)
        .map(pair => Some(pair.0))
        .map_err(issue => {
          match issue {
            InstalledRun(Unsupported) => Unsupported
            _ => ForeignOriginal
          }
        })
      Ok(None) => Ok(None)
      Err(InvalidLimits | WorkLimit) => Err(Unsupported)
      Err(_) => Err(ForeignOriginal)
    }
    {
      installed_environment: readers.catalog.installed_environment,
      project_selection,
      project_listings: readers.catalog.project_listings.filter(original => {
        project_selection == Some(original.selection)
      }),
      sites,
      store_lookup,
      prepared,
      protocols: bodies,
      direct: Some(direct),
      ordered,
    }
  })
}

///|
/// Only a resolved Project row has no operator input position. A directory
/// merely present in the installation must not bind unrelated Effects.
fn NativeLocalInputCatalog::effect_sites(
  self : Self,
  ordered : Array[(NativeRegisteredEffectInput, ModelApprovalSelection)],
) -> (String?, NativeLocalSiteInventory?) {
  if ordered.any(input => input is (SiteRows(_), ProjectInput)) {
    (
      self.project_selection,
      join_native_local_site_sources(self.project, self.site),
    )
  } else {
    (None, self.site)
  }
}

///|
fn NativeLocalRequestSourceReaders::registered_effect_rows(
  readers : Self,
  direct : @host.ClientDirectAcquisitionOccurrences,
  bodies : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[
  Array[(NativeRegisteredEffectInput, ModelApprovalSelection)],
  @local.ClientInstalledManagedRunIssue,
] {
  let protocols : Ref[@planning.QueryEvidenceContracts?] = Ref(None)
  let ordered = []
  for slot in 0..<@host.client_direct_acquisition_occurrence_count(direct) {
    guard native_effect_input_occurrence(direct, slot) is Some(occurrence) else {
      return Err(ForeignOriginal)
    }
    let facts = occurrence.facts
    let (stage, ordinal, _) = occurrence.coordinates
    guard readers.select_original_input(
        occurrence.subject,
        facts.source_ref,
        facts.source_contract_cid,
      )
      is Some(input) else {
      return Err(SourceInputUnavailable(stage, ordinal))
    }
    let row : NativeRegisteredEffectInput = match input.view {
      Some({ owner: Declaration, profile, port, }) => {
        guard readers.catalog.files is Some(files) && port is Some(site) else {
          return Err(ForeignOriginal)
        }
        match
          prepare_file_effect_view(
            occurrence,
            files.declarations,
            files.listings,
            site,
            profile,
          ) {
          Ok(file) => DeclaredFile(file)
          Err(issue) => return Err(issue)
        }
      }
      Some({ profile, port, .. }) =>
        match
          select_native_local_effect_site_source(
            occurrence,
            Some(profile),
            port,
          ) {
          Ok(row) => SiteRows(row)
          Err(issue) => return Err(issue)
        }
      None =>
        match
          readers.select_effect_borrowed_query(
            direct, occurrence, input, bodies, protocols, contracts,
          ) {
          Ok(Some(query)) => ResidentQuery(query)
          Ok(None) => return Err(SourceInputUnavailable(stage, ordinal))
          Err(issue) => return Err(issue)
        }
    }
    ordered.push((row, input.position))
  }
  Ok(ordered)
}

///|
fn NativeRegisteredEffectInputs::file_effect_plan_inputs(
  self : Self,
) -> NativeFileEffectPlanInputs {
  let inputs = []
  let transfer = []
  let execution = []
  for (source, _) in self.ordered {
    let (input, transfer_bytes, execution_bytes) = match source {
      DeclaredFile(file) =>
        (
          file._retained_input,
          file._retained_profile.transfer_bytes,
          file._retained_profile.execution_bytes,
        )
      ResidentQuery(query) => (query.input, 0L, query.scratch_bytes)
      SiteRows(row) =>
        (row.input, row.profile.transfer_bytes, row.profile.execution_bytes)
    }
    inputs.push(input)
    transfer.push(transfer_bytes)
    execution.push(execution_bytes)
  }
  {
    sources: inputs,
    protocols: self.protocols,
    transfer_bytes: transfer,
    execution_bytes: execution,
  }
}

///|
/// Build and adopt the registered Effect's managed Work under the same
/// Request. Both entry points retain the Work before returning its body.
fn[I] NativeRegisteredEffectPlan::adopt_work(
  self : Self,
  first : NativeLocalEffectCompilation,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  inputs : NativeRegisteredEffectInputs,
  contracts : @local.ClientInstalledSequenceContracts,
  retain : (NativeLocalFileEffectWork) -> Unit,
  body_returned : () -> Unit,
  values~ : @local.ClientLocalValuesInstallationData?,
  model_work~ : Array[NativeClientMockModelWork] = [],
  live~ : () -> Bool,
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalEffectPreparationIssue,
] {
  self
  .prepare_registered_file_effect_plan(
    first,
    inputs,
    contracts,
    values,
    model_work,
    inputs.sites.map(ports => (ports, live)),
  )
  .map_err(issue => {
    match issue {
      Plan(cause) => NativeLocalEffectPreparationIssue::RegisteredPlan(cause)
      _ => NativeLocalEffectPreparationIssue::Adoption(issue)
    }
  })
  .bind(selected => {
    first
    .adopt_effect_work_in_original_read(
      parent,
      input,
      body,
      selected.plan,
      [],
      work => {
        inputs.retain_bound_sources(work, selected.site)
        selected.retain_work(work, retain)
      },
      body_returned,
      keyed=selected.keyed.map(site => (site, contracts)),
    )
    .map_err(issue => NativeLocalEffectPreparationIssue::Adoption(issue))
  })
}

///|
fn NativeRegisteredEffectInputs::retain_bound_sources(
  self : Self,
  work : NativeLocalFileEffectWork,
  site : NativeLocalRegisteredEffectSourcePorts?,
) -> Unit {
  work.acquisition.bound_inputs = Some(self)
  work.acquisition.registered_site = site
  work.acquisition.project_selection = self.project_selection
}

///|
priv struct NativeRegisteredFileEffectPlan {
  plan : @local.ClientInstalledEffectManagedPlan
  site : NativeLocalRegisteredEffectSourcePorts?
  content : NativeLocalScheduledContent?
  keyed : NativeLocalSiteKeyedPlan?
}

///|
// Keep the selected Content owner with the same Work before entering its DAG.
// Initial admission and signed recovery both return it through Work cleanup.
fn NativeRegisteredFileEffectPlan::retain_work(
  self : Self,
  work : NativeLocalFileEffectWork,
  retain : (NativeLocalFileEffectWork) -> Unit,
) -> Unit {
  work.store_content = self.content
  retain(work)
}

///|
fn NativeRegisteredEffectPlan::prepare_registered_file_effect_plan(
  self : Self,
  first : NativeLocalEffectCompilation,
  inputs : NativeRegisteredEffectInputs,
  contracts : @local.ClientInstalledSequenceContracts,
  values : @local.ClientLocalValuesInstallationData?,
  model_work : Array[NativeClientMockModelWork],
  site : (NativeLocalSiteInventory, () -> Bool)?,
) -> Result[NativeRegisteredFileEffectPlan, NativeLocalFileEffectAdoptionIssue] {
  guard physical_equal(inputs.prepared, first.materials.prepared) else {
    return Err(Plan(ForeignOriginal))
  }
  let model = first.prepare_effect_model_plan(model_work) catch {
    ModelDemand(ExecutionCapacity | PublicationCapacity) =>
      return Err(Plan(InsufficientCapacity))
    Managed(issue) => return Err(Plan(issue))
    _ => return Err(Plan(ForeignOriginal))
  }
  let keyed = if model.demand is None &&
    self.members.all(selected => selected is Store(_)) {
    match inputs.store_lookup {
      Ok(keyed) => keyed
      Err(issue) => return Err(Plan(issue))
    }
  } else {
    None
  }
  let plan_inputs = inputs.file_effect_plan_inputs()
  let bodies = first.file_effect_plan_bodies(contracts, values, plan_inputs) catch {
    Managed(issue) => return Err(Plan(issue))
    _ => return Err(Plan(ForeignOriginal))
  }
  let catalog = inputs.catalog()
  let selected_site = site.bind(pair => inputs.site_ports(pair.0, pair.1))
  let prepared = first.materials.prepared
  let (content, content_work) = if self.members.any(selected => {
      selected is Store(_)
    }) &&
    first.materials.compilation.compiled.serialization is Some(component) &&
    (
      first.model_compiled is None ||
      @host.client_task_compilation_terminal_model_content(
        first.materials.compilation.compiled,
      )
      is Some(_)
    ) {
    let compiled = match first.model_compiled {
      Some(original) if @host.client_task_compilation_terminal_model_content(
          first.materials.compilation.compiled,
        )
        is Some(selected) &&
        physical_equal(selected, component) => original
      Some(_) => return Err(Plan(ForeignOriginal))
      None => {
        guard @host.client_effect_allowed_serialization_run(first.allowed)
          is Ok(original) else {
          return Err(Plan(ForeignOriginal))
        }
        original
      }
    }
    let owner = NativeLocalScheduledContent::new(compiled, component.task)
    match
      @local.prepare_installed_effect_buffered_content(
        prepared,
        compiled,
        first.materials.compilation,
        first.definition,
        contracts,
        bodies,
        native_scheduled_content_physical(),
        (step, limits) => owner.retain_step(step, limits),
      ) {
      Ok(value) => (Some(value), Some(owner))
      Err(issue) => return Err(Plan(issue))
    }
  } else {
    (None, None)
  }
  let plan = first.prepare_checked_file_effect_plan(
    plan_inputs,
    contracts,
    bodies,
    Array::from_fixed_array(self.demands()),
    model.demand,
    content,
    model.provider_factory,
  ) catch {
    Managed(issue) => return Err(Plan(issue))
    _ => return Err(Plan(ForeignOriginal))
  }
  check_effect_catalog_plan(catalog, plan)
  .map_err(issue => NativeLocalFileEffectAdoptionIssue::Plan(issue))
  .map(_ => { plan, site: selected_site, content: content_work, keyed, })
}

///|
fn NativeRegisteredEffectInputs::site_ports(
  self : Self,
  site : NativeLocalSiteInventory,
  live : () -> Bool,
) -> NativeLocalRegisteredEffectSourcePorts? {
  let sources = self.site_rows()
  if sources.is_empty() {
    None
  } else {
    Some({ sources, site: Some(site), live, })
  }
}

///|
fn check_effect_catalog_plan(
  catalog : Array[NativeLocalEffectBorrowedQuery],
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Result[Unit, @local.ClientInstalledManagedRunIssue] {
  let demands = []
  for source in catalog {
    guard source.selection.val is Some((capacity, physical, demand)) &&
      @local.prepared_installed_effect_managed_query_requirement(
        plan,
        source.slot,
      )
      is Ok(requirement) &&
      @planning.query_requirement_source(requirement).0 == source.source_ref &&
      @local.installed_selected_query_matches(capacity, requirement) &&
      physical.original.matches_query_capacity(capacity) else {
      return Err(ForeignOriginal)
    }
    demands.push(demand)
  }
  guard @resident.check_resident_source_installation_limits(demands) is Ok(_) else {
    return Err(InsufficientCapacity)
  }
  Ok(())
}

///|
pub(all) enum NativeLocalModelEffectSelectionIssue {
  ResumeEffectConfiguration
  ResumeEffectFile(NativeLocalFilePreparationIssue)
  ResumeEffectUnsupported
  ResumeEffectJournal(NativeLocalAdoptionIssue)
  ResumeEffectSelection(@local.ClientInstalledManagedRunIssue)
}

///|
pub struct NativeLocalModelEffectSelection {
  priv writers : NativeLocalSelectedEffectWriters
  priv inputs : NativeRegisteredEffectInputs
  priv listings : NativeLocalListingOrigins
  installation : @local.ClientLocalRunInstallationData
}

///|
/// Prepare the original installed Effect and its checked Query readers while
/// the Journal Read is still entered. The frontend lends the physical reader.
pub fn NativeLocalJournalCapture::select_model_effect_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  file : NativeLocalFileRun,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  http_sizing : NativeSavedCreateTransportSizing?,
  contracts : @local.ClientInstalledSequenceContracts,
  continuation : NativeEffectModelResume,
  project_files~ : NativeLocalProjectFiles?,
  project_workspace~ : Int64 = 0L,
  cooperative~ : ((String) -> @resident.ResidentCooperativeSourceRead)? = None,
) -> Result[
  NativeLocalModelEffectSelection,
  NativeLocalModelEffectSelectionIssue,
] {
  let model = continuation.claimed()
  guard saved.retention is Some(retention) &&
    installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    return Err(ResumeEffectConfiguration)
  }
  let (principal, _) = policy.subjects()
  self
  .prepare_registered_effect_in_original_read(
    materials.prepared,
    http_sizing,
    store_principal=Some(principal),
  )
  .map_err(issue => ResumeEffectJournal(issue))
  .bind(plan => {
    let selected_inputs = match
      select_native_local_registered_effect_inputs(materials.prepared) {
      Err(issue) => return Err(ResumeEffectSelection(issue.managed_issue()))
      Ok(value) => value
    }
    let expected = saved.project_source_selection
    guard !(selected_inputs is NoAcquisitions(_) && expected is Some(_)) else {
      return Err(ResumeEffectConfiguration)
    }
    guard physical_equal(model.capture, self) &&
      @host.client_request_identity_relation(model.request, saved.request)
      is SameRequest &&
      policy.scope == @host.client_request_authority_scope_cid(saved.request) else {
      return Err(ResumeEffectConfiguration)
    }
    // A Project writer and a recovered acquisition borrow the same adopted
    // declarations. Registered writers with no acquisitions already hold all
    // the originals required by this preparation.
    let context = match (plan, selected_inputs) {
      (Some(_), NoAcquisitions(_)) => None
      _ =>
        match self.adopted_sdk_source_in_original_read() {
          Ok(Some(context)) => Some(context)
          Ok(None) if expected is Some(_) =>
            match self.request_environment_without_installed_source(policy) {
              Ok(context) => Some(context)
              Err(issue) => return Err(ResumeEffectJournal(issue))
            }
          Ok(None) => return Err(ResumeEffectUnsupported)
          Err(issue) => return Err(ResumeEffectJournal(issue))
        }
    }
    let files = match context {
      Some({ source: Some(installed), .. }) =>
        match
          file.prepare_installed_declarations(
            self,
            installed,
            principal,
            (retained, working) => {
              self.fund_saved_result_read_metadata(retained, working)
            },
            effect_runtime=Some(runtime),
          ) {
          Ok(files) => files
          Err(issue) => return Err(ResumeEffectFile(issue))
        }
      _ => None
    }
    let inputs = match selected_inputs {
      NoAcquisitions(inputs) => inputs
      Acquisitions(acquisitions) => {
        guard context is Some(context) else {
          return Err(ResumeEffectConfiguration)
        }
        let checked = match
          self.registered_effect_request_environment_in_original_read(
            runtime,
            context,
            policy.effect_preparation_visibility(self),
          ) {
          Ok({ registered_effect: Some(_), .. } as checked) => checked
          Ok(_) => return Err(ResumeEffectConfiguration)
          Err(issue) => return Err(ResumeEffectJournal(issue))
        }
        match
          file.restore_model_project_in_original_read(
            self,
            expected,
            files,
            principal,
            policy.scope,
            project_files,
            project_workspace,
            () => Ok(checked.environment),
          ) {
          Ok(_) => ()
          Err(
            WholeModelAdoption(issue)
            | WholeModelFile(RecoveredFilePreparation(Authority(issue))),
          ) => return Err(ResumeEffectJournal(issue))
          Err(WholeModelFile(RecoveredFilePreparation(issue))) =>
            return Err(ResumeEffectFile(issue))
          Err(_) => return Err(ResumeEffectConfiguration)
        }
        let sites = match self.recovered_model_site_descriptions(checked) {
          Ok(value) => value
          Err(issue) => return Err(ResumeEffectJournal(issue))
        }
        // Recovery borrows descriptions only. No Site reader is attached to
        // the Work, and every occurrence must have a signed holding.
        let readers = file.request_source_readers(
          context.source.map(sources => (sources, self)),
          file.recovered_request_sites(sites),
          declarations=files,
          cooperative~,
        )
        let protocols = match
          acquisitions.query_protocols_in_original_read(runtime) {
          Ok(value) => value
          Err(issue) => return Err(ResumeEffectSelection(issue.managed_issue()))
        }
        let selected = match
          acquisitions.bind_readers(readers, protocols, contracts) {
          Ok(selected) => selected
          Err(issue) => return Err(ResumeEffectSelection(issue))
        }
        // Only the ordered inputs of this Work participate in its Source
        // selection. The writer is selected from its own adopted originals.
        if verify_recovered_project_selection(
            expected,
            selected.project_selection,
          )
          is Err(_) {
          return Err(ResumeEffectConfiguration)
        }
        match self.effect_input_positions(selected, context.source) {
          Err(ModelAuthorizationAdoption(issue)) =>
            return Err(ResumeEffectJournal(issue))
          Err(ModelAuthorizationOriginalChanged) =>
            return Err(ResumeEffectConfiguration)
          Err(_) => return Err(ResumeEffectUnsupported)
          Ok(_) => ()
        }
        let (principal, connection) = policy.subjects()
        let authorized = self.with_current_adoption_material_in_original_read((
          host,
          material,
          _,
        ) => {
          guard physical_equal(host, policy.host) &&
            model.current_model_execution_account(host, material) is Ok(account) else {
            return Err(CustodyLost)
          }
          let check : NativeLocalSourceReadCheck = (tuple, site) => {
            self.work_source_read_authorization(
              account,
              connection,
              tuple,
              self.site_read_outcome(
                account,
                site,
                tuple,
                self.evaluate_read_account(account, tuple),
              ),
              NoSourceReadGrant,
            )
          }
          guard authorize_recovered_effect_inputs(
              principal,
              connection,
              selected.ordered,
              check,
            )
            is Ok(_) else {
            return Err(Journal(AuthorizationDenied))
          }
          Ok(())
        })
        if authorized is Err(issue) {
          return Err(ResumeEffectJournal(issue))
        }
        selected
      }
    }
    let writers = match plan {
      Some(original) => RegisteredEffectWriters(original)
      None => {
        guard files is Some(declarations) &&
          native_local_file_effect_writers_match(
            materials.prepared,
            declarations.effect_writes,
          ) else {
          return Err(ResumeEffectUnsupported)
        }
        ProjectEffectWriters(declarations.effect_writes)
      }
    }
    Ok({
      writers,
      inputs,
      listings: file.recovered_listing_origins(),
      installation: { ..installation, retention, },
    })
  })
}

///|
/// A signed selector names an environment, not permission for its sibling
/// inputs. Reuse the same Account and Site decisions as physical acquisition.
fn authorize_recovered_effect_inputs(
  principal : String,
  connection : String,
  inputs : Array[(NativeRegisteredEffectInput, ModelApprovalSelection)],
  check : NativeLocalSourceReadCheck,
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  for (input, _) in inputs {
    let source : NativeLocalWorkSourceOriginal = match input {
      DeclaredFile(file) =>
        RegisteredEffectKeyedSource({
          authority: file._retained_profile.source_authority(),
          resource: file._retained_resource,
        })
      ResidentQuery(query) => ResidentSourceRefs([query.source_ref])
      SiteRows(row) => RegisteredEffectSources([row])
    }
    let allowed = authorize_native_local_work_source(
      principal, connection, source, check,
    )
    if allowed is Err(_) {
      return allowed
    }
  }
  Ok(())
}

///|
pub(all) enum NativeLocalResumedEffectWriters {
  ProjectResumeWriters(Array[LocalProjectMockWriteInstallation])
  RegisteredResumeWriters(NativeLocalRegisteredEffectPorts)
}

///|
/// Lend only the physical transport for the original registered writer.
/// Project writers are already adopted and carry no transport callback.
pub fn[Issue] NativeLocalModelEffectSelection::bind_resumed_writers(
  self : Self,
  bind : (NativeRegisteredEffectPlan) -> Result[
    NativeLocalRegisteredEffectPorts,
    Issue,
  ],
) -> Result[NativeLocalResumedEffectWriters, Issue] {
  match self.writers {
    RegisteredEffectWriters(original) =>
      bind(original).map(ports => RegisteredResumeWriters(ports))
    ProjectEffectWriters(original) => Ok(ProjectResumeWriters(original))
  }
}

///|
/// Adopt the selected installed Effect Plan on the Model's original
/// recovery Request. Catalog selection lends checked input capacity only.
pub fn[I] NativeLocalModelEffectSelection::adopt_resumed_model_work(
  self : Self,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  continuation : NativeEffectModelResume,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  retain : (NativeLocalFileEffectWork) -> Unit,
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalFileEffectAdoptionIssue,
] {
  let model = continuation.claimed()
  guard restore_native_local_effect_model_compilation(
      saved,
      materials,
      continuation,
      self.inputs.files(),
    )
    is Ok(first) &&
    native_model_plan_quantities(materials.compilation.compiled.infers)
    is Some(quantities) &&
    continuation.matches_work(model) &&
    @host.client_infer_occurrence_source_receipts(model.graph.occurrence)
    is Ok(required) &&
    continuation.source_captures().progress.verify_receipts(required) is Ok(_) else {
    return Err(ModelBounds)
  }
  // The scheduler binds each slot before any Work opens.
  // Supply the same ordered originals only after Plan selection.
  let captures : Array[NativeClientMockModelWork] = Array(
    capacity=continuation.works.length(),
  )
  let capture_recipes = []
  let planned = match self.writers {
    RegisteredEffectWriters(original) =>
      original.prepare_registered_file_effect_plan(
        first,
        self.inputs,
        contracts,
        self.installation.source_free,
        captures,
        None,
      )
    ProjectEffectWriters(installations) => {
      let plan = first.prepare_project_file_effect_plan(
        self.inputs,
        installations,
        contracts,
        self.installation.store_record_bytes.to_int(),
        self.installation.source_free,
        captures,
        capture_recipes,
      ) catch {
        issue => return Err(ProjectPlan(issue))
      }
      Ok({ plan, site: None, content: None, keyed: None, })
    }
  }
  planned.bind(selected => {
    guard selected.site is None else { return Err(Plan(ForeignOriginal)) }
    let work = NativeLocalFileEffectWork::new(
      first,
      materials.prepared,
      selected.plan,
      capture_recipes,
    )
    work.acquisition.recovery = Some((self.listings, self.inputs))
    self.inputs.retain_bound_sources(work, selected.site)
    work.resumed_model = Some((saved, continuation))
    selected.retain_work(work, retain)
    captures.append(continuation.works)
    @local.adopt_request_recovered_effect_model_run(
      parent,
      input,
      first.request,
      first.definition,
      materials,
      model.compiled,
      selected.plan,
      quantities,
      scopes => work.scopes = Some(scopes),
    )
    .map_err(issue => NativeLocalFileEffectAdoptionIssue::Adoption(issue))
    .map(managed => (work, managed))
  })
}

///|
/// The actual reader and its response stay together through the receipt Write.
priv struct NativeReceivedEffectSource {
  access : NativeLocalRelationOriginalAccess
  original : NativeLocalFileEffectSourceOriginal
  entry : NativeBoundSourceStart
  input : @rows.RowCapturedInput
}

///|
/// Each admitted Direct slot owns either its original live RowRun receipt or
/// the exact receipt reconstructed from the Run's saved body.
pub(all) enum NativeLocalEffectSourceReceipt {
  LiveEffectSource(
    @rows.RowCapturedInput,
    NativeLocalFileEffectSourceOriginal,
    String,
  )
  RestoredEffectSource(NativeRecoveredEffectQuery)
}

///|
pub struct NativeLocalFileEffectSources {
  priv mut recovery : (NativeLocalListingOrigins, NativeRegisteredEffectInputs)?
  priv mut project_selection : String?
  mut registered_site : NativeLocalRegisteredEffectSourcePorts?
  priv mut bound_inputs : NativeRegisteredEffectInputs?
  priv mut restored_lookup : NativeModelSourceBody?
  priv mut source_evidence_prefix : NativeLocalFileEffectEvidence?
  direct_receipts : Map[Int32, NativeLocalEffectSourceReceipt]
  sources : Array[@row_file.NativeRelationFileCapture]
  site_returns : Array[() -> Bool]
  priv mut unresolved_provider : NativeLocalSourceReadFailure?
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
  source_failures : Array[@row_file.NativeRelationFileFailure]
}

///|
pub fn NativeLocalFileEffectSources::new() -> NativeLocalFileEffectSources {
  {
    recovery: None,
    project_selection: None,
    registered_site: None,
    bound_inputs: None,
    restored_lookup: None,
    source_evidence_prefix: None,
    direct_receipts: Map([]),
    sources: [],
    site_returns: [],
    unresolved_provider: None,
    returned_source_credentials: [],
    source_failures: [],
  }
}

///|
/// Lend only the captures in this Model's acknowledged claim. The capture
/// receipts are retained alongside the original managed source returns.
pub fn NativeLocalFileEffectWork::restore_model_query_inputs(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  saved : @host.ClientModelResumePreparationOriginal,
  model : NativeClientMockModelWork,
  current : () -> Bool,
) -> Result[Unit, @local.ClientSourceCaptureIssue] {
  let acquisition = self.acquisition
  let definition_cid = @publication.publication_contract_identity(
    saved.definition,
  )
  guard self.read_lifetime.is_live() &&
    acquisition.direct_receipts.is_empty() &&
    acquisition.recovery is Some((listings, inputs)) &&
    model.request == self.first.request &&
    physical_equal(model.definition, self.first.definition) &&
    @publication.publication_contract_identity(model.definition) ==
    definition_cid &&
    self.resumed_model is Some((original, continuation)) &&
    physical_equal(saved, original) &&
    continuation.matches_work(model) &&
    physical_equal(
      model.graph,
      self.first._retained_models[continuation.active].graph,
    ) else {
    return Err(BindingMismatch)
  }
  restore_recorded_effect_queries(
    continuation.source_captures(),
    listings,
    inputs,
    run,
    self.first.request,
    saved,
    self.first.materials,
    () => self.read_lifetime.is_live() && current(),
    query => {
      acquisition.direct_receipts[query.slot] = RestoredEffectSource(query)
      acquisition.site_returns.push(() => {
        @local.close_accounted_client_source_capture(
          query.capture,
          quantum=@local.whole_file_current_work(),
        )
      })
    },
  )
}

///|
fn NativeLocalRelationOriginalAccess::require_registered_effect_current(
  self : Self,
  start : NativeValuesWorkStart,
  owner_current : () -> Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if !owner_current() {
    return Err(AuthorizationDenied)
  }
  if self.source is RegisteredEffectSources(sources) && !sources.is_empty() {
    for source in sources {
      let selected : NativeLocalRelationOriginalAccess = {
        base: self.base.for_effect_source(start, source.slot, source.source_ref),
        source: RegisteredEffectSources([source]),
      }
      match selected.require_current_effect_source(start) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    return Ok(())
  }
  self.require_current_effect_source(start)
}

///|
fn NativeLocalRelationOriginalAccess::require_current_effect_source(
  self : Self,
  start : NativeValuesWorkStart,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  // Credential reauthorization may already be in the Source Read. The same
  // access borrows that flight and uses the original claim between requests.
  self.base
  .require_work_current(start, source=self.source, observe_fresh_run=true)
  .map_err(issue => {
    match issue {
      AuthorizationDenied => NativeClientSourceWorkIssue::AuthorizationDenied
      Start(issue) => issue
      issue => OriginalOperation(issue)
    }
  })
}

///|
/// Classify a refusal at the physical Source boundary. Waiting decisions
/// belong to preflight, before opening or entering any Source.
fn before_effect_source_acquisition(
  issue : NativeClientSourceWorkIssue,
) -> Error {
  match issue {
    OriginalOperation(SourceDelegationUnavailable) =>
      NativeLocalFileEffectAcquisitionIssue::SiteRefused(DelegationUnavailable)
    OriginalOperation(SourceAccountDenied) =>
      NativeLocalFileEffectAcquisitionIssue::SiteRefused(AccountDenied)
    _ => NativeLocalDirectFileEffectIssue::Authority(issue)
  }
}

///|
async fn[T] read_current_registered_effect_source(
  current : () -> Result[Unit, NativeClientSourceWorkIssue],
  read : async () -> T noraise,
) -> T raise Error {
  if current() is Err(issue) {
    raise before_effect_source_acquisition(issue)
  }
  let original = read()
  if current() is Err(issue) {
    raise NativeLocalDirectFileEffectIssue::Authority(issue)
  }
  original
}

///|
priv struct NativeEffectSourceOccurrence {
  decisions : @strategy_view.BoundSourceDecisions
  ordinal : Int32
  slot : Int32
  input : NativeRegisteredEffectInput
}

///|
fn NativeEffectSourceOccurrence::enter(
  self : Self,
  access : NativeLocalRelationOriginalAccess,
  start : NativeValuesWorkStart,
) -> Result[NativeBoundSourceStart, NativeClientValuesWorkIssue] {
  access.enter_source_acquisition(start, self.decisions, self.ordinal)
}

///|
fn NativeLocalFileEffectSources::retain_effect_source(
  self : Self,
  occurrence : NativeEffectSourceOccurrence,
  acquired : NativeReceivedEffectSource,
  completed : String,
) -> Unit raise NativeLocalDirectFileEffectIssue {
  guard occurrence.decisions.at(occurrence.ordinal) is Some(decision) &&
    acquired.entry.ordinal == occurrence.ordinal &&
    acquired.entry.address == decision.occurrence_address() &&
    acquired.entry.revision > 0L &&
    !self.direct_receipts.contains(occurrence.slot) else {
    raise Host(ForeignOriginal)
  }
  self.direct_receipts[occurrence.slot] = LiveEffectSource(
    acquired.input,
    acquired.original,
    completed,
  )
}

///|
/// Acquire each registered Query on the admitted Plan and retain its physical
/// return before the controlled operation returns the original Read.
async fn NativeLocalFileEffectWork::capture_registered_source(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  selected : NativeLocalRelationOriginalAccess,
  ledger : @resources.Ledger,
  namespace_id : String,
  physical : NativeLocalRegisteredEffectSourcePorts,
  occurrence : NativeEffectSourceOccurrence,
  source : NativeLocalEffectSiteSource,
  stopped : Ref[Bool],
  stop : () -> Unit,
  owner_current : () -> Bool,
) -> NativeReceivedEffectSource raise Error {
  guard source.slot == occurrence.slot else {
    raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
  }
  let request = self.first.request
  let original : NativeLocalFileEffectSourceOriginal = match
    @local.installed_effect_managed_source_input_kind(
      run,
      self._retained_prepared,
      request,
      source.slot,
    ) {
    Ok(WholeSourceInput) =>
      match
        @local.prepared_installed_effect_managed_whole_source(
          self._retained_plan,
          source.slot,
        ) {
        Ok((selected, acquisition, _)) =>
          WholeEffectInput(selected, acquisition)
        Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
      }
    Ok(QuerySourceInput) =>
      match
        @local.prepared_installed_effect_managed_source(
          self._retained_plan,
          source.slot,
        ) {
        Ok((_, _, acquisition, _)) =>
          QueryEffectInput(acquisition, source.profile.input_limits)
        Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
      }
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
  }
  guard source.port is Some(port) else {
    raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
  }
  let read_scope = selected.source_read_scope(grant => {
    self.acquisition.returned_source_credentials.push(grant)
  })
  let require_current = () => {
    selected.require_registered_effect_current(start, owner_current)
  }
  let (observed, entry) = match
    operation.with_original_controlled_work(
      namespace_id,
      @host.client_request_authority_scope_cid(request),
      @publication.publication_contract_identity(self.first.definition),
      async fn() noraise {
        let read = async fn() noraise {
          let entry = match occurrence.enter(selected, start) {
            Ok(value) => value
            Err(issue) =>
              return Err(
                before_effect_source_acquisition(OriginalOperation(issue)),
              )
          }
          let obtained = (port.read)({
            source: source.source_ref,
            occurrence: EffectSourceRead(
              self._retained_prepared,
              source.slot,
              source.coordinates,
            ),
            identity: request,
            definition: self.first.definition,
            owner: run,
            ledger,
            live: () => !stopped.val && (physical.live)(),
            current: () => require_current() is Ok(_),
            read_scope,
          })
          self.acquisition.site_returns.push(obtained.close)
          if source_provider_outcome_unresolved(obtained.failure) {
            // Preserve the provider observation even if the final authority
            // check refuses to deliver the Rows from this Read.
            self.acquisition.unresolved_provider = obtained.failure
          }
          Ok((obtained, entry))
        }
        read_current_registered_effect_source(require_current, read) catch {
          issue => Err(issue)
        }
      },
      issue => NativeLocalDirectFileEffectIssue::Store(issue),
      stop=Some(() => {
        stopped.val = true
        stop()
      }),
    ) {
    Ok(value) => value
    Err(issue) => raise issue
  }
  if observed.failure is Some(issue) {
    match issue {
      FileResponse(cause) =>
        raise NativeLocalFileEffectAcquisitionIssue::Advance(cause)
      _ => raise NativeLocalFileEffectAcquisitionIssue::SiteRefused(issue)
    }
  }
  guard observed.capture is Some(capture) &&
    @rows.row_capture_input(capture) is Some(input) else {
    raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  }
  { access: selected, original, entry, input, }
}

///|
async fn NativeLocalFileEffectWork::capture_borrowed_query(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  acquisition_access : NativeLocalRelationOriginalAccess,
  ledger : @resources.Ledger,
  occurrence : NativeEffectSourceOccurrence,
  selected : NativeLocalEffectBorrowedQuery,
  namespace_id : String,
  current : () -> Bool,
) -> NativeReceivedEffectSource raise Error {
  let index = occurrence.slot
  let prepared = self._retained_prepared
  let request = self.first.request
  let (requirement, capacity) = match
    @local.installed_effect_managed_registered_query_capture(
      run, prepared, request, index,
    ) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
  }
  guard selected.selection.val is Some((original, physical, _)) &&
    physical_equal(capacity, original) &&
    physical.original.matches_query_capacity(capacity) &&
    physical_equal(requirement, physical.original.requirement()) else {
    raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
  }
  let { base: access, source, } = acquisition_access
  let refused = Ref(None)
  let stopped = Ref(false)
  let live = () => !stopped.val && current()
  let require_current = () => {
    if live() {
      access.require_work_current(start, source~, observe_fresh_run=true)
    } else {
      Err(AuthorizationDenied)
    }
  }
  if require_current() is Err(issue) {
    raise before_effect_source_acquisition(OriginalOperation(issue))
  }
  let observed : Result[NativeReceivedEffectSource, Error] = operation.with_original_controlled_work(
    namespace_id,
    @host.client_request_authority_scope_cid(request),
    @publication.publication_contract_identity(self.first.definition),
    async fn() noraise {
      let entry : Ref[NativeBoundSourceStart?] = Ref(None)
      let task = physical.original.acquisition(
        ledger,
        @publication.publication_contract_identity(self.first.definition),
        live,
        authorize_start=() => {
          // The reservation has no send right. Recheck the same Read
          // after yielding to the controlled operation and before opening.
          match require_current() {
            Ok(_) =>
              match occurrence.enter(acquisition_access, start) {
                Ok(acknowledged) => {
                  entry.val = Some(acknowledged)
                  true
                }
                Err(issue) => {
                  refused.val = Some(issue)
                  false
                }
              }
            Err(issue) => {
              refused.val = Some(issue)
              false
            }
          }
        },
      )
      let acquired = (physical.acquire)(task)
      let outcome : Result[NativeReceivedEffectSource, Error] = match acquired {
        Ok(original) => {
          self.acquisition.site_returns.push(() => {
            original.release_borrowed_capture(ledger)
          })
          guard entry.val is Some(acknowledged) &&
            @local.installed_effect_managed_source_occurrence(
              run, prepared, request, index,
            )
            is Ok((_, _, task)) &&
            original.borrow_query_input(ledger, task, requirement)
            is Some((source, reservation, holding)) &&
            @rows.borrow_query_row_capture(
              task, requirement, source, ledger, reservation, holding,
            )
            is Some(input) else {
            return Err(NativeLocalDirectFileEffectIssue::Host(ForeignOriginal))
          }
          Ok({
            access: acquisition_access,
            original: BorrowedQueryEffectInput(original, requirement),
            entry: acknowledged,
            input,
          })
        }
        Err((issue, close)) => {
          self.acquisition.site_returns.push(close)
          let failure : Error = match refused.val {
            Some(original) =>
              before_effect_source_acquisition(OriginalOperation(original))
            None => NativeLocalFileEffectAcquisitionIssue::CatalogRefused(issue)
          }
          Err(failure)
        }
      }
      outcome
    },
    issue => {
      let failure : Error = NativeLocalDirectFileEffectIssue::Store(issue)
      failure
    },
    stop=Some(() => stopped.val = true),
  )
  match observed {
    Err(issue) => raise issue
    Ok(original) => {
      if require_current() is Err(issue) {
        raise NativeLocalDirectFileEffectIssue::Authority(
          OriginalOperation(issue),
        )
      }
      original
    }
  }
}

///|
fn NativeLocalFileEffectSources::prepare_source_cleanup(
  self : Self,
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
) -> Result[Bool, @row_file.NativeRelationFileIssue] {
  // Returning Store children may have left this Request's physical Read.
  // Failed acquisitions can hold that same Read even before the first capture.
  match
    @row_file.enter_original_file_source_cleanup(
      arena,
      execution,
      self.sources,
      self.source_failures,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  for failure in self.source_failures {
    match failure.retry_cleanup() {
      Err(issue) => return Err(issue)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
  }
  self.source_failures.clear()
  self.source_failures.shrink_to_fit()
  Ok(true)
}

///|
pub fn NativeLocalFileEffectSources::close_captures(
  self : Self,
) -> Result[Bool, @row_file.NativeRelationFileIssue] {
  while self.site_returns.last() is Some(close) {
    if !close() {
      return Ok(false)
    }
    self.site_returns.pop() |> ignore
  }
  for source in self.sources {
    match source.close() {
      Err(issue) => return Err(issue)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
  }
  Ok(true)
}

///|
pub fn NativeLocalFileEffectSources::release_capture_aliases(
  self : Self,
) -> Unit {
  self.registered_site = None
  self.sources.clear()
  self.sources.shrink_to_fit()
  self.direct_receipts.clear()
  self.restored_lookup = None
  self.bound_inputs = None
}

///|
/// Lend the original physical input sequence to the checked Effect DAG.
fn NativeLocalEffectCompilation::borrow_file_effect_captured_inputs(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  receipts : NativeLocalFileEffectSources,
) -> Result[
  Array[@execution_query.CapturedInputSource],
  @local.ClientInstalledManagedRunIssue,
] {
  if receipts.direct_receipts.is_empty() {
    return Ok([])
  }
  guard @local.installed_effect_source_acquisition_ledger(
      run,
      self.materials.prepared,
      self.request,
    )
    is Ok(ledger) &&
    @local.installed_effect_managed_operation_plan(
      run,
      self.materials.prepared,
      self.request,
    )
    is Ok(plan) &&
    @local.prepared_installed_effect_source_occurrences(
      plan,
      self.materials.prepared,
      self.request,
    )
    is Ok(Some(direct)) else {
    return Err(ForeignOriginal)
  }
  let sources = []
  let count = @host.client_direct_acquisition_occurrence_count(direct)
  for slot in 0..<count {
    let source = match receipts.direct_receipts.get(slot) {
      None => continue
      Some(LiveEffectSource(input, _, _)) =>
        @rows.row_captured_input_source(input)
      Some(RestoredEffectSource(query)) => {
        guard @host.client_direct_acquisition_occurrence_at(direct, slot)
          is Some((_, _, task)) &&
          query.task == task &&
          physical_equal(query.ledger, ledger) &&
          query.matches_plan(plan, slot) else {
          return Err(ForeignOriginal)
        }
        @local.accounted_client_source_capture_source(query.capture)
      }
    }
    guard source is Some(source) else { return Err(ForeignOriginal) }
    sources.push(source)
  }
  guard sources.length() == receipts.direct_receipts.length() else {
    return Err(ForeignOriginal)
  }
  Ok(sources)
}

///|
pub fn NativeLocalEffectSourceReceipt::row_input(
  self : Self,
) -> @rows.RowCapturedInput? {
  match self {
    LiveEffectSource(input, _, _) => Some(input)
    RestoredEffectSource(saved) =>
      @local.accounted_client_source_capture_input(saved.capture)
  }
}

///|
fn NativeLocalEffectSourceReceipt::completed(self : Self) -> String {
  match self {
    LiveEffectSource(_, _, completed) => completed
    RestoredEffectSource(saved) => saved.completed
  }
}

///|
fn NativeLocalFileEffectSources::latest_receipt(self : Self) -> String? {
  let mut latest = None
  for _, receipt in self.direct_receipts {
    let at = receipt.completed()
    if latest is None || (latest is Some(previous) && at > previous) {
      latest = Some(at)
    }
  }
  latest
}

///|
pub(all) enum NativeLocalManagedFileSources {
  Query(Array[NativeRelationFileQuerySource])
  WholeSet(Array[NativeRelationFileWholeSource])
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
}

///|
pub(all) struct NativeLocalSiteProfile {
  connection : String
  account : @authorization.AdmittedAccountConfiguration?
  standard_account : NativeLocalStandardProjectAccount?
  declaration : @rows.RowDeclaration
  provider : @execution.ExecutionCapacity?
  listing_report : @execution.ExecutionCapacity?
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
pub(all) struct NativeLocalSiteSources {
  collections : Array[@source_publication.AdoptedPublishedStoreReference]
  describe : (String) -> NativeLocalSiteProfile?
  read : NativeLocalSiteRead
  read_keyed : async (NativeLocalSiteKeyedRequest) -> NativeLocalSiteKeyedOutcome noraise
}

///|
fn NativeLocalSiteSources::checked_profile(
  self : Self,
  source_ref : String,
  contract_cid : String,
) -> NativeLocalSiteProfile? {
  guard (self.describe)(source_ref) is Some(profile) &&
    @rows.row_declaration_view(profile.declaration, source_ref) is Some(view) &&
    view.view_cid == contract_cid else {
    return None
  }
  Some(profile)
}

///|
fn NativeLocalSiteSources::supplies_model_input(
  self : Self,
  prepared : @host.PreparedClientProgram,
  project_listing_only~ : Bool = false,
) -> Bool {
  let checked = @strategy.graph_program(@host.prepared_client_graph(prepared))
  let mut found = false
  for index in 0..<@checked.source_execution_count(checked) {
    let execution = @checked.source_execution_at(checked, index).unwrap()
    let subject = @checked.source_execution_subject(execution)
    if @checked.source_execution_kind(execution) is @checked.CarrierResponse &&
      subject.request is @sourceviews.Direct(_, _) {
      let source = subject.source
      let declaration = @sourceviews.declaration(source)
      if project_listing_only && declaration.resource != "files" {
        return false
      }
      let reference = "connector://\{declaration.connector}/\{declaration.resource}#\{@sourceviews.selected_name(source)}"
      // The original View CID also binds its Source data-policy CID.
      let matches = self.checked_profile(
          reference,
          @sourceviews.selected_cid(source),
        )
        is Some(_)
      if !project_listing_only && matches {
        return true
      }
      if project_listing_only && !matches {
        return false
      }
      found = found || matches
    }
  }
  found
}

///|
priv enum NativeLocalRequestReadPort {
  DeclaredRows(NativeLocalDeclaredFileSources)
  SiteRows(NativeLocalSiteSources)
  CatalogRows(NativeLocalCatalogReadPort)
}

///|
priv struct NativeLocalCatalogReadPort {
  original : NativeLocalResidentSourceSettingsOriginal
  physical : (() -> Result[
    (@resident.ResidentSourcePhysical, String),
    NativeLocalFilePreparationIssue,
  ])?
}

///|
pub struct NativeLocalFileCompute {
  priv settings : @native_engine.RegisteredNativeComputeSettings
  priv physical : @resident.ResidentCooperativeCompute?
}

///|
pub struct NativeLocalRequestSourceReaders {
  priv ports : Array[NativeLocalRequestReadPort]
  priv compute : Result[
    NativeLocalFileCompute?,
    NativeLocalFilePreparationIssue,
  ]
}

///|
pub fn NativeLocalDeclaredFileSources::request_source_readers(
  self : Self,
) -> NativeLocalRequestSourceReaders {
  native_local_declared_request_readers(Some(self), None)
}

///|
fn native_local_declared_request_readers(
  file_sources : NativeLocalDeclaredFileSources?,
  site : NativeLocalSiteSources?,
  compute~ : Result[NativeLocalFileCompute?, NativeLocalFilePreparationIssue] = Ok(
    None,
  ),
) -> NativeLocalRequestSourceReaders {
  let ports = []
  if file_sources is Some(original) {
    ports.push(DeclaredRows(original))
  }
  if site is Some(original) {
    ports.push(SiteRows(original))
  }
  { ports, compute, }
}

///|
pub fn NativeLocalFileRun::request_source_readers(
  self : Self,
  adopted : NativeLocalInstalledSources?,
  journal : NativeLocalJournalCapture,
  site : NativeLocalSiteSources?,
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
  let readers = native_local_declared_request_readers(
    declarations,
    self.project_site,
    compute~,
  )
  if site is Some(adopted_site) &&
    !(self.project_site is Some(original) &&
    physical_equal(original, adopted_site)) {
    readers.ports.push(SiteRows(adopted_site))
  }
  if adopted is Some(adopted) &&
    adopted.originals.any(source => source is Resident(_)) {
    // Request preparation suspends the original Journal Read. Lend the
    // checked root now and leave the physical opening to the selected reader.
    let root = journal.managed_root_path_in_original_read()
    for source in adopted.originals {
      if source is Resident(original) {
        let physical = Ref(None)
        readers.ports.push(
          CatalogRows({
            original,
            physical: Some(() => {
              if physical.val is Some(ready) {
                return Ok(ready)
              }
              let path = match root {
                Ok(Some(path)) => path
                Ok(None) => return Err(Installation)
                Err(issue) => return Err(Authority(issue))
              }
              let read = cooperative.map(lend => {
                lend(original.engine_registration())
              })
              resident_whole_source_physical(original.settings, read).map(port => {
                let ready = (port, path)
                physical.val = Some(ready)
                ready
              })
            }),
          }),
        )
      }
    }
  }
  readers
}

///|
priv enum NativeLocalSelectedReader {
  SelectedDeclared(NativeLocalDeclaredFileSources)
  SelectedSite(NativeLocalSiteSources, NativeLocalSiteProfile)
  SelectedCatalog(NativeLocalCatalogReadPort, NativeLocalResidentSourceBinding)
}

///|
fn NativeLocalRequestSourceReaders::select(
  self : Self,
  source_ref : String,
  contract_cid : String,
) -> NativeLocalSelectedReader raise LocalFilePreparationStop {
  for port in self.ports {
    match port {
      DeclaredRows(files) =>
        if files.declarations.any(file => {
            @rows.row_declaration_view(file._retained_declaration, source_ref)
            is Some(view) &&
            view.view_cid == contract_cid
          }) ||
          (
            files.listings is Some(listings) &&
            listings.any(listing => {
              @rows.row_declaration_view(
                listing._retained_original._retained_declaration,
                source_ref,
              )
              is Some(view) &&
              view.view_cid == contract_cid
            })
          ) {
          return SelectedDeclared(files)
        }
      SiteRows(site) =>
        if site.checked_profile(source_ref, contract_cid) is Some(profile) {
          return SelectedSite(site, profile)
        }
      CatalogRows(catalog) =>
        if catalog.original.settings.sources
          .iter()
          .find_first(source => {
            source.source_ref == source_ref &&
            source.source_contract_cid == contract_cid
          })
          is Some(source) {
          return SelectedCatalog(catalog, source)
        }
    }
  }
  raise FilePreparationStop(Selection)
}

///|
// Locate an exact checked target in the caller's current declarations. The
// caller retains the original installation and the backed Query scope.
fn local_command_file_row(
  declarations : Array[LocalProjectMockSourceDeclaration],
  connector : String,
  resource : String,
) -> (LocalProjectMockSourceDeclaration, LocalProjectMockRowBinding) raise LocalFilePreparationStop {
  for declaration in declarations {
    if declaration._retained_connection == connector {
      for row in declaration._retained_rows {
        if row.view.resource == resource {
          return (declaration, row)
        }
      }
    }
  }
  raise FilePreparationStop(Selection)
}

///|
// Query locators keep captured-task order. The declared provider is only
// borrowed from the checked source target; the later Read owns access.
fn local_native_query_file_row(
  declarations : Array[LocalProjectMockSourceDeclaration],
  direct : @host.ClientDirectAcquisitionOccurrences,
  index : Int32,
) -> (LocalProjectMockSourceDeclaration, LocalProjectMockRowBinding) raise LocalFilePreparationStop {
  guard @host.client_direct_acquisition_occurrence_at(direct, index)
    is Some((_, _, task)) &&
    task == index &&
    @host.client_direct_acquisition_occurrence_subject(direct, index)
    is Some(subject) else {
    raise FilePreparationStop(Selection)
  }
  let target = @sourceviews.declaration(subject.source)
  let (declaration, row) = local_command_file_row(
    declarations,
    target.connector,
    target.resource,
  )
  let input = @local.installed_projected_file_input_policy(row.limits.page)
  let (provider, limits) = row.provider
    .query_read(input.max_rows)
    .unwrap_or_else(() => raise FilePreparationStop(Capacity))
  (declaration, { ..row, limits, provider, })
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
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
) -> Result[NativeLocalManagedFileSources, NativeLocalFilePreparationIssue] {
  try {
    let selected = match
      @local.prepare_request_native_file_source_inputs(
        parent,
        input,
        request,
        None,
      ) {
      Ok(value) => value
      Err(issue) => raise FilePreparationStop(FileInputs(issue))
    }
    let direct = match selected {
      @local.WholeSourceInputs(direct, originals) =>
        return prepare_native_local_whole_files_request_module(
          parent,
          input,
          prepared,
          request,
          readers,
          contracts,
          direct,
          originals,
          original_run=Some(original_run),
          dispatch_materials~,
        )
      @local.MissingQueryContracts(direct) => direct
      @local.QuerySourceInputs(_, _) => raise FilePreparationStop(Selection)
    }
    guard bodies is Some((query, evidence)) else {
      raise FilePreparationStop(MissingQueryContracts)
    }
    let (sources, capacities, transport, executing) = native_local_file_preparation_result(
      @local.collect_request_native_query_capture_inputs(
        parent,
        input,
        prepared,
        direct,
        query,
        evidence,
        protocols => {
          let collected = collect_native_query_capture_inputs(
            prepared,
            readers,
            direct,
            protocols,
            (query, evidence),
            contracts,
          ) catch {
            FilePreparationStop(issue) => return Err(issue)
          }
          Ok((collected, collected.1))
        },
        issue => FileInputs(issue),
      ),
    )
    prepare_native_installed_capture_module(
      parent,
      input,
      prepared,
      request,
      @local.CaptureQueries(capacities),
      transport,
      executing,
      contracts,
      false,
      readers.compute_capability(),
      original_run=Some(original_run),
      dispatch_materials~,
    )
    Ok(Query(sources))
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
fn NativeLocalRequestSourceReaders::select_query_occurrence(
  self : Self,
  direct : @host.ClientDirectAcquisitionOccurrences,
  occurrence : Int32,
) -> (@planning.QuerySourceEvidenceFacts, NativeLocalSelectedReader) raise LocalFilePreparationStop {
  guard @host.client_direct_acquisition_occurrence_subject(direct, occurrence)
    is Some(subject) &&
    @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
    raise FilePreparationStop(Selection)
  }
  (facts, self.select(facts.source_ref, facts.source_contract_cid))
}

///|
// The same installed engine supplies the selection, capture quote, and
// physical input on any current Request that uses this Catalog.
fn NativeLocalCatalogReadPort::select_catalog_query(
  self : Self,
  binding : NativeLocalResidentSourceBinding,
  task : Int32,
  requirement : @planning.QueryRequirement,
  protocols : @planning.QueryEvidenceContracts,
  protocol_bodies : (String, String),
  fragment : String?,
  receive : @native_engine.RegisteredNativeQueryReceive?,
) -> (
  @local.ClientInstalledCaptureCapacity,
  @resident.ResidentPhysicalSourceInput,
  @resident.ResidentSourceInstallationDemand,
) raise LocalFilePreparationStop {
  guard receive is Some(receive) && self.physical is Some(open) else {
    raise FilePreparationStop(Selection)
  }
  guard fragment is Some(fragment) else {
    raise FilePreparationStop(MissingQueryContracts)
  }
  let (physical, root) = native_local_file_preparation_result(open())
  let original = binding.physical_source(
    self.original.settings,
    physical,
    root,
    fragment,
  )
  let source = {
    ..original,
    query_contract_body: protocol_bodies.0,
    evidence_contract_body: protocol_bodies.1,
  }
  let (capacity, physical) = match
    (self.original.settings.source_engine.select_query)(
      task,
      source,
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
  let amounts = @local.installed_capture_capacity_values(capacity)
  (
    capacity,
    physical,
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
struct NativeLocalEffectCatalogQuery {
  source_ref : String
  input : @local.ClientInstalledEffectSourceInput
  scratch_bytes : Int64
  selection : Ref[
    (
      @local.ClientInstalledCaptureCapacity,
      @resident.ResidentPhysicalSourceInput,
      @resident.ResidentSourceInstallationDemand,
    )?,
  ]
}

///|
fn NativeLocalRequestSourceReaders::select_effect_catalog_queries(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  query_contracts : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[
  Array[NativeLocalEffectCatalogQuery],
  @local.ClientInstalledManagedRunIssue,
] {
  if !self.ports.any(port => port is CatalogRows(_)) {
    return Ok([])
  }
  guard @host.select_client_effect_direct_acquisition_occurrences(
      prepared,
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(direct) else {
    return Err(ForeignOriginal)
  }
  let selected = []
  let mut other = false
  for index in 0..<@host.client_direct_acquisition_occurrence_count(direct) {
    let (facts, reader) = self.select_query_occurrence(direct, index) catch {
      FilePreparationStop(Selection) => {
        other = true
        continue
      }
      FilePreparationStop(_) => return Err(ForeignOriginal)
    }
    match reader {
      SelectedCatalog(port, binding) =>
        selected.push((index, facts, port, binding))
      _ => other = true
    }
  }
  if selected.is_empty() {
    return Ok([])
  }
  // Row and Catalog inputs already share the Common Plan. Keep the existing
  // one-kind custody rule until the same Work can return both physical forms.
  guard !other &&
    query_contracts is Some((query, evidence) as bodies) &&
    @rows.admit_row_acquisition_contracts(query, evidence) is Ok(protocols) else {
    return Err(Unsupported)
  }
  let (_, fragment, _) = @local.installed_sequence_bodies(contracts)
  let queries = []
  for (index, facts, port, binding) in selected {
    let settings = port.original.settings
    let receive = (settings.source_engine.query_receive)(settings.compute)
    let selection = Ref(None)
    let input = @local.prepare_installed_effect_registered_query_source_input({
      rows: { source_ref: facts.source_ref, max_rows: receive.max_rows(), },
      capture: requirement => {
        if selection.val is Some((capacity, _, _)) {
          if @local.installed_selected_query_matches(capacity, requirement) {
            Some(capacity)
          } else {
            None
          }
        } else {
          let original = port.select_catalog_query(
            binding,
            index,
            requirement,
            protocols,
            bodies,
            fragment,
            Some(receive),
          ) catch {
            FilePreparationStop(_) => return None
          }
          selection.val = Some(original)
          Some(original.0)
        }
      },
    })
    match input {
      Ok(input) =>
        queries.push({
          source_ref: facts.source_ref,
          input,
          scratch_bytes: binding.memory_bytes,
          selection,
        })
      Err(issue) => return Err(issue)
    }
  }
  Ok(queries)
}

///|
fn collect_native_query_capture_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  direct : @host.ClientDirectAcquisitionOccurrences,
  protocols : @planning.QueryEvidenceContracts,
  protocol_bodies : (String, String),
  contracts : @local.ClientInstalledSequenceContracts,
) -> (
  Array[NativeRelationFileQuerySource],
  Array[@local.ClientInstalledCaptureCapacity],
  Array[Int64],
  Array[Int64],
) raise LocalFilePreparationStop {
  let count = @host.client_direct_acquisition_occurrence_count(direct)
  let sources : Array[NativeRelationFileQuerySource] = []
  let capacities : Array[@local.ClientInstalledCaptureCapacity] = []
  let transport : Array[Int64] = []
  let executing : Array[Int64] = []
  let resident_demands : Array[@resident.ResidentSourceInstallationDemand] = []
  let (values, fragment, ordered) = @local.installed_sequence_bodies(contracts)
  for index in 0..<count {
    let (facts, selected) = readers.select_query_occurrence(direct, index)
    let file = match selected {
      SelectedDeclared(files) =>
        Some(local_native_query_file_row(files.declarations, direct, index))
      _ => None
    }
    let receive = match selected {
      SelectedCatalog(port, _) => {
        let settings = port.original.settings
        Some((settings.source_engine.query_receive)(settings.compute))
      }
      _ => None
    }
    let registered_rows : @local.ClientQueryRowBound? = match file {
      Some((_, row)) =>
        Some({
          source_ref: facts.source_ref,
          max_rows: row.limits.page.max_rows,
        })
      None =>
        receive.map(limits => {
          source_ref: facts.source_ref,
          max_rows: limits.max_rows(),
        })
    }
    let requirement = native_local_file_preparation_result(
      @local.prepare_local_query_occurrence_requirement(
        prepared,
        direct,
        index,
        contracts,
        values,
        fragment,
        ordered,
        registered_rows~,
      ).map_err(issue => Requirement(issue)),
    )
    if selected is SelectedCatalog(port, binding) {
      let (capacity, physical, demand) = port.select_catalog_query(
        binding, index, requirement, protocols, protocol_bodies, fragment, receive,
      )
      resident_demands.push(demand)
      sources.push({ row: None, physical: CatalogQuery(physical), })
      capacities.push(capacity)
      transport.push(0L)
      executing.push(demand.scratch_bytes)
      continue
    }
    let (
      declaration,
      physical,
      provider_capacity,
      listing_report,
      transfer_bytes,
      execution_bytes,
    ) = if selected is SelectedSite(site, profile) {
      let source_ref = facts.source_ref
      let keyed = match native_local_site_keyed_plan(prepared, site, count) {
        Ok(value) => value
        Err(_) => raise FilePreparationStop(Selection)
      }
      (
        profile.declaration,
        SiteRow(source_ref, profile.source_authority(), site, keyed),
        native_local_file_preparation_result(
          profile.query_capacity().map_err(issue => Authority(issue)),
        ),
        profile.listing_report,
        profile.transfer_bytes,
        profile.execution_bytes,
      )
    } else {
      guard file is Some((declaration, row)) else {
        raise FilePreparationStop(Selection)
      }
      let bytes = row.limits.page.max_bytes.to_int64()
      (
        declaration._retained_declaration,
        FileRow(row.provider, row._retained_selection, row.limits),
        Some(row.provider.capacity()),
        None,
        bytes,
        bytes,
      )
    }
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
        file_query_page=file.map(value => value.1.limits.page),
      ).map_err(issue => AcquisitionRow(issue)),
    )
    let capacity = (match provider_capacity {
      provider if listing_report is Some(_) &&
        @rows.row_acquisition_is_listing(acquisition) =>
        @local.installed_listing_row_capture_capacity(acquisition, provider)
      Some(_) =>
        @local.installed_provider_row_capture_capacity(
          acquisition, provider_capacity,
        )
      None => @local.installed_row_capture_capacity(acquisition)
    }).unwrap_or_else(() => raise FilePreparationStop(Capacity))
    sources.push({ row: Some((declaration, acquisition)), physical, })
    capacities.push(capacity)
    transport.push(transfer_bytes)
    executing.push(execution_bytes)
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
  sources : @local.ClientInstalledCapturePlanSources,
  transport : Array[Int64],
  scratch : Array[Int64],
  contracts : @local.ClientInstalledSequenceContracts,
  whole : Bool,
  compute_engine : @connector.CapabilityDescription?,
  original_run~ : @local.ClientInstalledCaptureRun?,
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
    () => Ok((sources, transport, scratch)),
    manifests=native_local_request_compilation_manifests(),
    retained_output=false,
    provider_factory=native_local_request_provider_factory(),
    original_run~,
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
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
  original_run~ : @local.ClientInstalledCaptureRun? = None,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
) -> Result[NativeLocalManagedFileSources, NativeLocalFilePreparationIssue] {
  try {
    let (sources, capacities, transport, executing) = native_capture_inputs_result(
      @local.collect_request_native_capture_inputs(parent, input, prepared, () => {
        Ok(
          native_local_whole_file_inputs(
            prepared, readers, contracts, direct, originals,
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
      @local.CaptureWholeInputs(capacities),
      transport,
      executing,
      contracts,
      true,
      readers.compute_capability(),
      original_run~,
      dispatch_materials~,
    )
    Ok(WholeSet(sources))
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
fn native_local_whole_file_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
  serialization~ : @host.ClientSerializationPlanGraph? = None,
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
    let source = originals[index]
    guard @host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((stage, source_index, _)) &&
      @host.client_source_acquisition_matches_program(
        prepared, stage, source_index, source,
      ) &&
      @planning.source_acquisition_evidence_facts(source) is Some(facts) else {
      raise FilePreparationStop(Selection)
    }
    let selected = readers.select(facts.source_ref, facts.source_contract_cid)
    if selected is SelectedCatalog(port, original) {
      let physical = port.physical.map(open => {
        native_local_file_preparation_result(open())
      })
      let (input, bytes, demand) = native_local_file_preparation_result(
        prepare_resident_whole_input(
          prepared,
          port.original.settings,
          original,
          physical,
          source,
          contracts,
          serialization~,
          input_only~,
        ),
      )
      sources.push(input)
      capacities.push(input.capacity)
      transport.push(bytes)
      executing.push(demand.scratch_bytes)
      demands.push(demand)
      continue
    }
    let (
      declaration,
      physical,
      limits,
      provider_capacity,
      listing_report,
      transfer_bytes,
      execution_bytes,
      projected_document,
    ) = if selected is SelectedSite(site, profile) {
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
      (
        profile.declaration,
        SiteInput(
          facts.source_ref,
          profile.source_authority(),
          site.read,
          profile.provider,
        ),
        profile.input_limits,
        profile.provider,
        profile.listing_report,
        profile.transfer_bytes,
        profile.execution_bytes,
        false,
      )
    } else {
      guard selected is SelectedDeclared(file_sources) else {
        raise FilePreparationStop(Selection)
      }
      let source_input = @sourceviews.mode_input(
        @sourceviews.source_acquisition_mode(source),
      )
      let target = @sourceviews.declaration(source_input)
      let (declaration, provider, selection, file_limits, listing) = if @environment.source_request_file_listing(
          @sourceviews.selected_contract(source_input),
        )
        is Some(_) {
        guard native_local_file_listing(
            file_sources.listings,
            target.connector,
            target.resource,
          )
          is Some((declaration, listing, binding)) else {
          raise FilePreparationStop(Selection)
        }
        (
          declaration,
          binding._retained_provider,
          binding._retained_selection,
          binding._retained_limits,
          Some(listing),
        )
      } else {
        let (declaration, row) = local_command_file_row(
          file_sources.declarations,
          target.connector,
          target.resource,
        )
        (declaration, row.provider, row._retained_selection, row.limits, None)
      }
      let page = file_limits.page
      let bytes = page.max_bytes.to_int64()
      let projected_document = listing is None && !provider.has_ordered_key()
      let limits = if projected_document {
        @local.installed_projected_file_input_policy(page)
      } else {
        @local.installed_row_input_policy(
          page.max_rows,
          page.max_bytes,
          page.max_nodes,
          page.max_depth,
          page.max_rows,
        )
      }
      let provider = if projected_document {
        provider
        .projected_read()
        .unwrap_or_else(() => raise FilePreparationStop(Capacity))
      } else {
        provider
      }
      (
        declaration._retained_declaration,
        FileInput(provider, selection, file_limits, listing),
        limits,
        Some(
          listing.map(value => value.capacity()).unwrap_or(provider.capacity()),
        ),
        None,
        if projected_document {
          0L
        } else {
          bytes
        },
        if projected_document {
          0L
        } else {
          bytes
        },
        projected_document,
      )
    }
    let capacity = match
      @local.prepare_installed_whole_source_capacity(
        prepared,
        source,
        declaration,
        contracts,
        limits,
        provider_capacity,
        listing_report~,
        serialization~,
        input_only~,
        projected_document~,
      ) {
      Ok(value) => value
      Err(issue) => raise FilePreparationStop(WholeCapacity(issue))
    }
    capacities.push(capacity)
    sources.push({ declaration: Some(declaration), capacity, physical, })
    transport.push(transfer_bytes)
    executing.push(execution_bytes)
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
fn NativeLocalModelSource::request_readers(
  self : Self,
  physical : (() -> Result[
    (@resident.ResidentSourcePhysical, String),
    NativeLocalFilePreparationIssue,
  ])?,
) -> NativeLocalRequestSourceReaders {
  match self {
    DeclaredModelSource(files) => files.request_source_readers()
    ResidentModelSource(original) =>
      { ports: [CatalogRows({ original, physical, })], compute: Ok(None), }
    SiteModelSource(site) =>
      native_local_declared_request_readers(None, Some(site))
  }
}

///|
fn collect_native_local_whole_model_inputs(
  prepared : @host.PreparedClientProgram,
  readers : NativeLocalRequestSourceReaders,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
) -> Result[
  (
    Array[NativeRelationFileWholeSource],
    Array[@local.ClientInstalledWholeSourceCapacity],
    Array[Int64],
    Array[Int64],
  ),
  NativeLocalFilePreparationIssue,
] {
  Ok(
    native_local_whole_file_inputs(
      prepared,
      readers,
      contracts,
      direct,
      originals,
      input_only=true,
    ),
  ) catch {
    FilePreparationStop(issue) => Err(issue)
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
/// Bind the selected Whole inputs and Model to the original capture module.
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
  providers : Int32,
  component_factory : ((
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider)?,
  components_factory : ((
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider)?,
  managed_root~ : String? = None,
  cooperative~ : @resident.ResidentCooperativeSourceRead? = None,
  site_readers~ : NativeLocalRequestSourceReaders? = None,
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
    whole_model=source is (ResidentModelSource(_) | SiteModelSource(_)),
  ) catch {
    issue => return Err(ModelFileSourceSelection(issue))
  }
  let (occurrences, originals) = direct
  if originals.is_empty() {
    return Err(ModelFileSourceMissing)
  }
  let physical = if source is ResidentModelSource(original) {
    guard managed_root is Some(root) else { return Err(ModelFileSourceMissing) }
    let selected = match
      resident_whole_source_physical(original.settings, cooperative) {
      Ok(value) => value
      Err(issue) => return Err(ModelFileSource(issue))
    }
    Some(() => Ok((selected, root)))
  } else {
    None
  }
  let material = collect_native_local_whole_model_inputs(
    prepared,
    site_readers.unwrap_or_else(() => source.request_readers(physical)),
    contracts,
    occurrences,
    originals,
  ).map_err(issue => {
    match issue {
      ResidentInstallationCapacity(cause) =>
        ModelFileInstallationCapacity(cause)
      _ => ModelFileSource(issue)
    }
  })
  material.bind(material => {
    let (sources, capacities, transport, executing) = material
    let content = native_file_model_content(compilation)
    try {
      let captured_module = @local.prepare_request_model_capture_module(
        parent,
        input,
        request,
        compiled,
        definition,
        compilation,
        [],
        "",
        "",
        transport,
        executing,
        contracts,
        true,
        providers,
        native_local_request_provider_factory(),
        whole_sources=capacities,
        component_factory~,
        components_factory~,
        terminal_content=content.map(run => run.ports()),
      )
      self.sources = Some(WholeSet(sources))
      self.model_content = content
      Ok(captured_module)
    } catch {
      issue => Err(ModelFileModule(issue))
    }
  })
}

///|
/// Select the same Whole inputs and physical port as ordinary acquisition.
/// The retained serialization component owns the suffix and its output demand.
fn[I] NativeLocalFileRun::prepare_terminal_source_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  component : @host.ClientSerializationPlanGraph,
  contracts : @local.ClientInstalledSequenceContracts,
  readers : NativeLocalRequestSourceReaders,
) -> Result[
  @local.ClientInstalledManagedCapturePlan,
  NativeLocalFilePreparationIssue,
] {
  if self.sources is Some(_) {
    return Err(InputOriginalUnavailable)
  }
  let (direct, originals) = match
    @local.prepare_request_native_file_source_inputs(
      parent,
      input,
      request,
      None,
      serialization=true,
    ) {
    Err(issue) => return Err(FileInputs(issue))
    Ok(WholeSourceInputs(direct, originals)) => (direct, originals)
    Ok(_) => return Err(Selection)
  }
  try {
    let (sources, capacities, transport, executing) = native_capture_inputs_result(
      @local.collect_request_native_capture_inputs(parent, input, prepared, () => {
        Ok(
          native_local_whole_file_inputs(
            prepared,
            readers,
            contracts,
            direct,
            originals,
            serialization=Some(component),
          ),
        ) catch {
          FilePreparationStop(issue) => Err(issue)
        }
      }),
    )
    @local.prepare_installed_managed_whole_serialization_sources_plan(
      prepared, request, component, capacities, transport, executing, contracts,
    )
    .map(value => {
      self.sources = Some(WholeSet(sources))
      value
    })
    .map_err(issue => WholeCapacity(issue))
  } catch {
    FilePreparationStop(issue) => Err(issue)
  }
}

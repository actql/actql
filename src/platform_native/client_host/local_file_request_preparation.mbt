///|
pub(all) enum NativeLocalManagedFileSources {
  Query(Array[NativeRelationFileQuerySource])
  WholeSet(Array[NativeRelationFileWholeSource])
}

///|
pub(all) struct NativeLocalSiteSourceAuthority {
  connection : String
  account : @authorization.AdmittedAccountConfiguration?
}

///|
pub(all) struct NativeLocalSiteProfile {
  connection : String
  account : @authorization.AdmittedAccountConfiguration?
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
  { connection: self.connection, account: self.account, }
}

///|
pub(all) struct NativeLocalSiteSources {
  describe : (String) -> NativeLocalSiteProfile?
  read : NativeLocalSiteRead
  read_keyed : async (NativeLocalSiteKeyedRequest) -> NativeLocalSiteKeyedOutcome noraise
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
  local_command_file_row(declarations, target.connector, target.resource)
}

///|
pub fn[I] prepare_native_local_file_request_module(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  sources : NativeLocalDeclaredFileSources?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  bodies : (String, String)?,
  site~ : NativeLocalSiteSources? = None,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
  resident~ : Array[NativeLocalCooperativeResidentSourceInstallation] = [],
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
          sources,
          contracts,
          assets,
          direct,
          originals,
          site~,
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
            sources,
            direct,
            protocols,
            (query, evidence),
            contracts,
            assets,
            site,
            resident,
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
      assets,
      false,
      dispatch_materials~,
      meter_materialized_data=sources.all(source => {
        source.physical is FileRow(_, _, _)
      }),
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
fn collect_native_query_capture_inputs(
  prepared : @host.PreparedClientProgram,
  declarations : NativeLocalDeclaredFileSources?,
  direct : @host.ClientDirectAcquisitionOccurrences,
  protocols : @planning.QueryEvidenceContracts,
  protocol_bodies : (String, String),
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  site : NativeLocalSiteSources?,
  resident : Array[NativeLocalCooperativeResidentSourceInstallation],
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
  let keyed = if site is Some(ports) {
    match native_local_site_keyed_plan(prepared, ports, count) {
      Ok(value) => value
      Err(_) => raise FilePreparationStop(Selection)
    }
  } else {
    None
  }
  let resident_demands : Array[@resident.ResidentSourceInstallationDemand] = []
  for index in 0..<count {
    let installed = if resident.is_empty() {
      None
    } else {
      guard @host.client_direct_acquisition_occurrence_subject(direct, index)
        is Some(subject) &&
        @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
        raise FilePreparationStop(Selection)
      }
      resident
      .iter()
      .find_first(binding => {
        binding.original.source_ref == facts.source_ref &&
        binding.original.source_contract_cid == facts.source_contract_cid
      })
    }
    let requirement = native_local_file_preparation_result(
      @local.prepare_local_query_occurrence_requirement(
        prepared,
        direct,
        index,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        duckdb_source_ref=installed.map(binding => binding.original.source_ref),
      ).map_err(issue => Requirement(issue)),
    )
    if installed is Some(binding) {
      let source = binding.source
      let profile : @local.ClientInstalledDuckDBProfile = {
        database_schema: source.database_schema,
        table: source.table,
        query_contract_body: source.query_contract_body,
        evidence_contract_body: source.evidence_contract_body,
      }
      guard (source.query_contract_body, source.evidence_contract_body) ==
        protocol_bodies else {
        raise FilePreparationStop(MissingQueryContracts)
      }
      guard @local.prepare_client_resident_duckdb_acquisition(
          requirement,
          profile,
          installed_planning?=binding.planning.map(plan => {
            (source.database_path, plan)
          }),
          admitted=protocols,
        )
        is Ok(chosen) &&
        @local.installed_duckdb_capture_capacity(chosen, profile~)
        is Some(capacity) &&
        @resident.prepare_resident_catalog_query(
          index, source, requirement, capacity,
        )
        is Ok(physical) else {
        raise FilePreparationStop(Selection)
      }
      let amounts = @local.installed_capture_capacity_values(capacity)
      resident_demands.push({
        source_ref: source.source_ref,
        source_contract_cid: source.source_contract_cid,
        limits: source.ledger,
        retained_bytes: amounts[0],
        execution_bytes: amounts[1],
        scratch_bytes: source.memory_bytes,
      })
      sources.push({ row: None, physical: CatalogQuery(physical), })
      capacities.push(capacity)
      transport.push(0L)
      executing.push(source.memory_bytes)
      continue
    }
    let (
      declaration,
      physical,
      provider_capacity,
      listing_report,
      transfer_bytes,
      execution_bytes,
    ) = if site is Some(site) {
      let (source_ref, _) = @planning.query_requirement_source(requirement)
      guard (site.describe)(source_ref) is Some(profile) else {
        raise FilePreparationStop(Selection)
      }
      (
        profile.declaration,
        SiteRow(source_ref, profile.source_authority(), site, keyed),
        profile.provider,
        profile.listing_report,
        profile.transfer_bytes,
        profile.execution_bytes,
      )
    } else {
      guard declarations is Some(files) else {
        raise FilePreparationStop(Selection)
      }
      let (declaration, row) = local_native_query_file_row(
        files.declarations,
        direct,
        index,
      )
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
      ).map_err(issue => AcquisitionRow(issue)),
    )
    let capacity = (match provider_capacity {
      None if listing_report is Some(_) &&
        @rows.row_acquisition_is_listing(acquisition) =>
        @local.installed_listing_row_capture_capacity(
          acquisition, listing_report,
        )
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
  assets : @host.ClientLocalProductAssets,
  whole : Bool,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
  meter_materialized_data~ : Bool = false,
) -> Unit raise LocalFilePreparationStop {
  @local.prepare_request_installed_capture_inventory(
    parent,
    input,
    prepared,
    request,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    () => Ok((sources, transport, scratch)),
    manifests=native_local_request_compilation_manifests(),
    retained_output=false,
    provider_factory=native_local_request_provider_factory(),
    dispatch_materials~,
    meter_materialized_data~,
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
  sources : NativeLocalDeclaredFileSources?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
  site~ : NativeLocalSiteSources? = None,
  dispatch_materials~ : @local.ClientCapturedTaskMaterialsSelection? = None,
) -> Result[NativeLocalManagedFileSources, NativeLocalFilePreparationIssue] {
  try {
    let (sources, capacities, transport, executing) = native_capture_inputs_result(
      @local.collect_request_native_capture_inputs(parent, input, prepared, () => {
        Ok(
          native_local_whole_file_inputs(
            prepared,
            sources,
            contracts,
            direct,
            originals,
            site,
            project_file_documents=true,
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
      assets,
      true,
      dispatch_materials~,
      meter_materialized_data=sources.all(source => {
        source.physical is FileInput(_, _, _, None)
      }),
    )
    Ok(WholeSet(sources))
  } catch {
    FilePreparationStop(issue) => Err(issue)
  }
}

///|
// Both File plans use the original Request's quoted Source vectors and the
// same Project locators. The caller owns their one later Plan constructor.
fn native_local_whole_file_inputs(
  prepared : @host.PreparedClientProgram,
  declared_files : NativeLocalDeclaredFileSources?,
  contracts : @local.ClientInstalledSequenceContracts,
  direct : @host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
  site : NativeLocalSiteSources?,
  serialization~ : @host.ClientSerializationPlanGraph? = None,
  project_file_documents~ : Bool = false,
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
  for index in 0..<originals.length() {
    let source = originals[index]
    guard @host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((stage, source_index, _)) &&
      @host.client_source_acquisition_matches_program(
        prepared, stage, source_index, source,
      ) else {
      raise FilePreparationStop(Selection)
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
    ) = if site is Some(site) {
      guard @planning.source_acquisition_evidence_facts(source) is Some(facts) &&
        (site.describe)(facts.source_ref) is Some(profile) else {
        raise FilePreparationStop(Selection)
      }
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
      guard declared_files is Some(file_sources) else {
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
      let projected_document = project_file_documents &&
        listing is None &&
        !provider.has_ordered_key()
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
        bytes,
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
  (sources, capacities, transport, executing)
}

///|
pub fn collect_native_local_whole_file_inputs(
  prepared : @host.PreparedClientProgram,
  file_sources : NativeLocalDeclaredFileSources,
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
      Some(file_sources),
      contracts,
      direct,
      originals,
      None,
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
    whole_model=source is ResidentModelSource(_),
  ) catch {
    issue => return Err(ModelFileSourceSelection(issue))
  }
  let (occurrences, originals) = direct
  if originals.is_empty() {
    return Err(ModelFileSourceMissing)
  }
  let material = match source {
    DeclaredModelSource(files) =>
      collect_native_local_whole_file_inputs(
        prepared, files, contracts, occurrences, originals,
      ).map_err(issue => ModelFileSource(issue))
    ResidentModelSource(original) => {
      guard managed_root is Some(root) else {
        return Err(ModelFileSourceMissing)
      }
      resident_whole_source_physical(original.settings, cooperative)
      .map_err(issue => ModelFileSource(issue))
      .bind(physical => {
        prepare_resident_whole_inputs(
          prepared,
          original.settings,
          Some((physical, root)),
          originals,
          contracts,
          issue => ModelFileSource(issue),
          issue => ModelFileInstallationCapacity(issue),
          input_only=true,
        )
      })
    }
  }
  material.bind(material => {
    let (sources, capacities, transport, executing) = material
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
      )
      self.sources = Some(WholeSet(sources))
      Ok(captured_module)
    } catch {
      issue => Err(ModelFileModule(issue))
    }
  })
}

///|
/// Select the same Whole inputs and physical port as ordinary acquisition.
/// The retained serialization component owns the suffix and its output demand.
pub fn[I] NativeLocalFileRun::prepare_terminal_source_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  component : @host.ClientSerializationPlanGraph,
  contracts : @local.ClientInstalledSequenceContracts,
  resident~ : (
    NativeLocalResidentSourceSettingsOriginal,
    String,
    @resident.ResidentCooperativeSourceRead?,
  )? = None,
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
        match resident {
          Some((installed, root, cooperative)) => {
            let settings = installed.settings
            resident_whole_source_physical(settings, cooperative).bind(physical => {
              prepare_resident_whole_inputs(
                prepared,
                settings,
                Some((physical, root)),
                originals,
                contracts,
                issue => issue,
                _ => Capacity,
                serialization=Some(component),
              )
            })
          }
          None =>
            Ok(
              native_local_whole_file_inputs(
                prepared,
                self.declarations,
                contracts,
                direct,
                originals,
                None,
                serialization=Some(component),
              ),
            ) catch {
              FilePreparationStop(issue) => Err(issue)
            }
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

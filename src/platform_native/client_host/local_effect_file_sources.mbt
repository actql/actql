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
  _retained_source : LocalProjectMockSourceDeclaration
  _retained_input : @local.ClientInstalledEffectSourceInput
  _retained_bounds : @rows.RowInputLimits
  _retained_reader : LocalProjectMockEffectReader
}

///|
fn LocalProjectMockEffectSourceInput::page_bytes(self : Self) -> Int64 {
  match self._retained_reader {
    Rows(row) => row.limits.page.max_bytes.to_int64()
    Files(_, _) => local_project_mock_file_limits().page.max_bytes.to_int64()
  }
}

///|
/// Bind the checked acquisition occurrences to their adopted file readers.
pub fn prepare_native_local_file_effect_sources(
  prepared : @host.PreparedClientEffectComputation,
  installed : (
    Array[LocalProjectMockSourceDeclaration],
    Array[LocalProjectMockFileSource]?,
  )?,
  allow_other_sources~ : Bool = false,
) -> Array[LocalProjectMockEffectSourceInput]? {
  guard @host.select_client_effect_direct_acquisition_occurrences(
      prepared,
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(occurrences) else {
    return None
  }
  let count = @host.client_direct_acquisition_occurrence_count(occurrences)
  if count == 0 {
    return Some([])
  }
  guard installed is Some((declarations, listings)) else { return None }
  let selected = []
  for index in 0..<count {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      @host.client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) else {
      return None
    }
    let declaration = @sourceviews.declaration(subject.source)
    let source = match
      declarations
      .iter()
      .find_first(value => {
        value._retained_connection == declaration.connector &&
        value._retained_declaration.views.any(view => {
          view.resource == declaration.resource
        })
      }) {
      Some(source) => source
      None if allow_other_sources => continue
      None => return None
    }
    // The installed Plan chooses the original Query/whole-input constructor.
    // This metadata adapter needs no second route derivation or dispatcher.
    let reader = match
      source._retained_rows
      .iter()
      .find_first(row => row.view.resource == declaration.resource) {
      Some(row) => Rows(row)
      None => {
        guard listings is Some(files) &&
          files
          .iter()
          .find_first(file => physical_equal(file._retained_original, source))
          is Some(file) &&
          file._retained_listings
          .iter()
          .find_first(pair => pair.1.listing.resource == declaration.resource)
          is Some((provider, _)) else {
          return None
        }
        Files(file, provider)
      }
    }
    let (provider, page) = match reader {
      Rows(row) => (row.provider.capacity(), row.limits.page)
      Files(original, listing) => {
        guard original.references.known is Some(_) else { return None }
        (listing.capacity(), local_project_mock_file_limits().page)
      }
    }
    let bounds = @local.installed_row_input_policy(
      page.max_rows,
      page.max_bytes,
      page.max_nodes,
      page.max_depth,
      page.max_rows,
    )
    guard @local.prepare_installed_effect_row_source_input(
        source._retained_declaration,
        RowProviderCapacity(provider),
        input_limits=Some(bounds),
      )
      is Ok(input) else {
      return None
    }
    selected.push({
      _retained_slot: index,
      _retained_coordinates: coordinates,
      _retained_source: source,
      _retained_input: input,
      _retained_bounds: bounds,
      _retained_reader: reader,
    })
  }
  Some(selected)
}

///|
pub(all) enum NativeLocalFileEffectSourceIssue {
  Route
  Read(@local.ClientInstalledManagedRunIssue)
  Physical(@row_file.NativeRelationFileFailure)
}

///|
pub(all) enum NativeLocalFileEffectSourceOriginal {
  WholeEffectInput(@sourceviews.SourceAcquisition, @rows.RowInputAcquisition)
  QueryEffectInput(@rows.RowAcquisition, @rows.RowInputLimits)
}

///|
pub struct NativeLocalEffectSiteSource {
  slot : Int32
  source_ref : String
  resource : String
  profile : NativeLocalSiteProfile
  input : @local.ClientInstalledEffectSourceInput
  coordinates : (Int32, Int32, Int32)
}

///|
fn select_native_local_effect_site_sources(
  prepared : @host.PreparedClientEffectComputation,
  site : NativeLocalSiteSources,
  files : Array[LocalProjectMockEffectSourceInput],
) -> Result[
  Array[NativeLocalEffectSiteSource],
  @local.ClientInstalledManagedRunIssue,
] {
  guard @host.select_client_effect_direct_acquisition_occurrences(
      prepared,
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(direct) else {
    return Err(ForeignOriginal)
  }
  let inputs = []
  let mut file_index = 0
  for index in 0..<@host.client_direct_acquisition_occurrence_count(direct) {
    if files.get(file_index) is Some(file) && file._retained_slot == index {
      file_index += 1
      continue
    }
    guard @host.client_direct_acquisition_occurrence_subject(direct, index)
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) &&
      site.checked_profile(facts.source_ref, facts.source_contract_cid)
      is Some(profile) &&
      @rows.row_declaration_view(profile.declaration, facts.source_ref)
      is Some(view) &&
      @host.client_direct_acquisition_occurrence_at(direct, index)
      is Some(coordinates) else {
      return Err(Unsupported)
    }
    let capacity = match profile.query_capacity() {
      Ok(capacity) => capacity
      Err(_) => return Err(InsufficientCapacity)
    }
    let row_capacity : @local.ClientInstalledEffectRowCapacity = match
      capacity {
      None => NoRowCapacity
      Some(report) if profile.provider is None &&
        profile.listing_report is Some(_) => SiteListingReportCapacity(report)
      Some(provider) => RowProviderCapacity(provider)
    }
    match
      @local.prepare_installed_effect_row_source_input(
        profile.declaration,
        row_capacity,
        input_limits=Some(profile.input_limits),
      ) {
      Ok(input) =>
        inputs.push({
          slot: index,
          source_ref: facts.source_ref,
          resource: view.resource,
          profile,
          input,
          coordinates,
        })
      Err(issue) => return Err(issue)
    }
  }
  Ok(inputs)
}

///|
pub fn prepare_native_local_registered_effect_plan(
  sources : Array[NativeLocalEffectSiteSource],
  prepared : @host.PreparedClientEffectComputation,
  request : @host.ClientRequestIdentity,
  query_contracts : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  operations : FixedArray[@local.ClientInstalledEffectOperationDemand],
  files~ : Array[LocalProjectMockEffectSourceInput] = [],
  catalog~ : Array[NativeLocalEffectCatalogQuery] = [],
  model~ : @local.ClientInstalledEffectModelDemand? = None,
  content~ : @local.ClientInstalledEffectContentPreparation? = None,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @compute_local.ManagedProvider,
  ] = native_local_request_provider_factory(),
) -> Result[
  @local.ClientInstalledEffectManagedPlan,
  @local.ClientInstalledManagedRunIssue,
] {
  guard catalog.is_empty() || (files.is_empty() && sources.is_empty()) else {
    return Err(Unsupported)
  }
  let (query, evidence) = query_contracts.unwrap_or(("", ""))
  let (inputs, transfer, execution) = if !catalog.is_empty() {
    (
      catalog.map(value => value.input),
      catalog.map(_ => 0L),
      catalog.map(value => value.scratch_bytes),
    )
  } else {
    let inputs = []
    let transfer = []
    let execution = []
    let mut file_index = 0
    let mut site_index = 0
    let count = files.length() + sources.length()
    for slot in 0..<count {
      if files.get(file_index) is Some(file) && file._retained_slot == slot {
        inputs.push(file._retained_input)
        let bytes = file.page_bytes()
        transfer.push(bytes)
        execution.push(bytes)
        file_index += 1
      } else if sources.get(site_index) is Some(source) && source.slot == slot {
        inputs.push(source.input)
        transfer.push(source.profile.transfer_bytes)
        execution.push(source.profile.execution_bytes)
        site_index += 1
      } else {
        return Err(ForeignOriginal)
      }
    }
    (inputs, transfer, execution)
  }
  @local.prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    inputs,
    query,
    evidence,
    transfer,
    execution,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    Array::from_fixed_array(operations),
    provider_factory~,
    model~,
    content~,
    runtime_admission=true,
  )
}

///|
/// Build and adopt the registered Effect's managed Work under the same
/// Request. Both entry points retain the Work before returning its body.
pub fn[I] NativeRegisteredEffectPlan::adopt_work(
  self : Self,
  first : NativeLocalEffectCompilation,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  query_contracts : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  retain : (NativeLocalFileEffectWork) -> Unit,
  body_returned : () -> Unit,
  model_work~ : Array[NativeClientMockModelWork] = [],
  catalog_readers~ : NativeLocalRequestSourceReaders? = None,
  site~ : (NativeLocalSiteSources, () -> Bool)? = None,
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalFileEffectAdoptionIssue,
] {
  self
  .prepare_registered_file_effect_plan(
    first, query_contracts, contracts, assets, model_work, catalog_readers, site,
  )
  .bind(selected => {
    first.adopt_effect_work_in_original_read(
      parent,
      input,
      body,
      selected.plan,
      [],
      work => {
        work.acquisition.catalog_queries.append(selected.catalog)
        work.acquisition.registered_site = selected.site
        work.store_content = selected.content
        retain(work)
      },
      body_returned,
      keyed=selected.keyed.map(site => (site, contracts)),
    )
  })
}

///|
priv struct NativeRegisteredFileEffectPlan {
  plan : @local.ClientInstalledEffectManagedPlan
  catalog : Array[NativeLocalEffectCatalogQuery]
  site : NativeLocalRegisteredEffectSourcePorts?
  content : NativeFileEffectContent?
  keyed : NativeLocalSiteKeyedPlan?
}

///|
fn NativeRegisteredEffectPlan::prepare_registered_file_effect_plan(
  self : Self,
  first : NativeLocalEffectCompilation,
  query_contracts : (String, String)?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  model_work : Array[NativeClientMockModelWork],
  catalog_readers : NativeLocalRequestSourceReaders?,
  site : (NativeLocalSiteSources, () -> Bool)?,
) -> Result[NativeRegisteredFileEffectPlan, NativeLocalFileEffectAdoptionIssue] {
  let model = if first._retained_models.is_empty() {
    None
  } else {
    Some(first.prepare_effect_model_plan(model_work)) catch {
      NativeLocalFileEffectPlanIssue::ModelDemand(
        ExecutionCapacity
        | PublicationCapacity,
      ) => return Err(Plan(InsufficientCapacity))
      _ => return Err(Plan(Unsupported))
    }
  }
  let provider_factory = match (model, first.model_compiled) {
    (Some(selected), Some(compiled)) if @host.prepared_client_uses_graph_carrier(
        compiled.owner,
      ) ||
      @host.prepared_client_has_graph_task_output(compiled.owner) =>
      base => {
        // The original Model and Graph providers keep their checked slots.
        // The Local module verifies unique selection and quotes each provider.
        let providers = selected.providers.copy()
        providers.append(@installed_families.graph_only_providers(base))
        providers
      }
    (Some(selected), _) => _ => selected.providers
    (None, _) => native_local_request_provider_factory()
  }
  let catalog = match catalog_readers {
    None => []
    Some(readers) =>
      match
        readers.select_effect_catalog_queries(
          first.materials.prepared,
          query_contracts,
          contracts,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Plan(issue))
      }
  }
  if first._retained_models is [selected, ..] &&
    @host.client_infer_occurrence_has_captured_sources(
      selected.graph.occurrence,
    ) &&
    first._retained_sources.is_empty() &&
    catalog.is_empty() {
    return Err(Plan(Unsupported))
  }
  let selected_site : NativeLocalRegisteredEffectSourcePorts? = if catalog.is_empty() &&
    site is Some((site, live)) {
    match
      select_native_local_effect_site_sources(
        first.materials.prepared,
        site,
        first._retained_sources,
      ) {
      Ok([]) => None
      Ok(sources) => Some({ sources, site, live, })
      Err(issue) => return Err(Plan(issue))
    }
  } else {
    None
  }
  let prepared = first.materials.prepared
  let keyed = if model is None &&
    selected_site is Some(physical) &&
    self.members.all(selected => selected is Store(_)) {
    match @host.select_client_effect_single_keyed_acquisition(prepared) {
      Ok(None) => None
      Ok(Some(acquisition)) => {
        guard select_native_local_site_keyed_plan(physical.site, acquisition)
          is Ok(site) else {
          return Err(Plan(ForeignOriginal))
        }
        Some(site)
      }
      Err(_) => return Err(Plan(Unsupported))
    }
  } else {
    None
  }
  let (content, content_work) = if model is None &&
    self.members.any(selected => selected is Store(_)) &&
    !@host.prepared_client_effect_serialization_occurrences(prepared).is_empty() {
    guard native_effect_source_free_store_content_run(first.allowed)
      is Some(compiled) &&
      @host.client_compiled_run_serialization(compiled) is Some(component) else {
      return Err(Plan(ForeignOriginal))
    }
    let owner = NativeFileEffectContent::new(compiled, component.task)
    match
      @local.prepare_installed_effect_buffered_content(
        prepared,
        compiled,
        first.materials.compilation,
        first.definition,
        contracts,
        assets,
        { cancel: () => true, stopped: () => true, cleanup: () => Ok(true), },
        (step, limits) => owner.retain_step(step, limits),
      ) {
      Ok(value) => (Some(value), Some(owner))
      Err(issue) => return Err(Plan(issue))
    }
  } else {
    (None, None)
  }
  prepare_native_local_registered_effect_plan(
    selected_site.map(site => site.sources).unwrap_or([]),
    first.materials.prepared,
    first.request,
    query_contracts,
    contracts,
    assets,
    self.demands(),
    files=first._retained_sources,
    catalog~,
    provider_factory~,
    model=model.map(selected => selected.demand),
    content~,
  )
  .map_err(issue => NativeLocalFileEffectAdoptionIssue::Plan(issue))
  .bind(plan => {
    if !first.http_effect_whole_sources_match(plan) {
      return Err(Plan(Unsupported))
    }
    let demands = []
    for slot, source in catalog {
      guard source.selection.val is Some((capacity, physical, demand)) &&
        @local.prepared_installed_effect_managed_query_requirement(plan, slot)
        is Ok(requirement) &&
        @planning.query_requirement_source(requirement).0 == source.source_ref &&
        @local.installed_selected_query_matches(capacity, requirement) &&
        physical.matches_query_capacity(capacity) else {
        return Err(Plan(ForeignOriginal))
      }
      demands.push(demand)
    }
    guard @resident.check_resident_source_installation_limits(demands) is Ok(_) else {
      return Err(Plan(InsufficientCapacity))
    }
    Ok({ plan, catalog, site: selected_site, content: content_work, keyed, })
  })
}

///|
pub(all) enum NativeRegisteredModelEffectSelectionIssue {
  ResumeEffectConfiguration
  ResumeEffectUnsupported
  ResumeEffectJournal(NativeLocalAdoptionIssue)
}

///|
pub struct NativeRegisteredModelEffectSelection {
  plan : NativeRegisteredEffectPlan
  priv queries : ((String, String), NativeLocalRequestSourceReaders)?
  installation : @local.ClientLocalRunInstallationData
}

///|
/// Prepare the original installed Effect and its checked Query readers while
/// the Journal Read is still entered. The frontend lends the physical reader.
pub fn NativeLocalJournalCapture::select_registered_model_effect_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  file : NativeLocalFileRun,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  http_sizing : NativeSavedCreateTransportSizing?,
  cooperative~ : ((String) -> @resident.ResidentCooperativeSourceRead)? = None,
) -> Result[
  NativeRegisteredModelEffectSelection,
  NativeRegisteredModelEffectSelectionIssue,
] {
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
    guard plan is Some(plan) else { return Err(ResumeEffectUnsupported) }
    let queries = if native_effect_has_no_source_acquisitions(
        materials.prepared,
      ) {
      None
    } else {
      guard runtime.query_contract_assets() is Ok(Some(query_contracts)) else {
        return Err(ResumeEffectConfiguration)
      }
      let adopted = match self.adopted_sdk_source_in_original_read() {
        Ok(Some(context)) if context.source.bind(source => source.resident())
          is Some(_) => context.source
        Ok(_) => return Err(ResumeEffectUnsupported)
        Err(issue) => return Err(ResumeEffectJournal(issue))
      }
      Some(
        (
          query_contracts,
          file.request_source_readers(
            adopted,
            self,
            None,
            declarations=None,
            cooperative~,
          ),
        ),
      )
    }
    Ok({ plan, queries, installation: { ..installation, retention, }, })
  })
}

///|
/// Adopt the selected installed Effect Plan on the Model's original
/// recovery Request. Catalog selection lends checked input capacity only.
pub fn[I] NativeRegisteredModelEffectSelection::adopt_resumed_model_work(
  self : Self,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  model : NativeClientMockModelWork,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  retain : (NativeLocalFileEffectWork) -> Unit,
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalFileEffectAdoptionIssue,
] {
  let has_queries = self.queries is Some(_)
  guard restore_native_local_effect_model_compilation(saved, materials, model)
    is Ok(first) &&
    native_model_plan_quantities([model.graph]) is Some(quantities) &&
    model.claimed_model_resume() is Some(claim) &&
    has_queries != claim.source_captures().is_empty() else {
    return Err(ModelBounds)
  }
  // The registered scheduler observes an empty HTTP Work slot while it
  // selects the Plan. Fill that same slot with the claimed Work before use.
  let captures : Array[NativeClientMockModelWork] = []
  self.plan
  .prepare_registered_file_effect_plan(
    first,
    self.queries.map(pair => pair.0),
    contracts,
    assets,
    captures,
    self.queries.map(pair => pair.1),
    None,
  )
  .bind(selected => {
    guard selected.catalog.is_empty() != has_queries &&
      selected.site is None &&
      selected.content is None else {
      return Err(Plan(ForeignOriginal))
    }
    let work = NativeLocalFileEffectWork::new(
      first,
      materials.prepared,
      selected.plan,
      [],
    )
    work.resumed_model = Some(saved)
    retain(work)
    captures.push(model)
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
pub struct NativeLocalFileEffectSources {
  mut registered_site : NativeLocalRegisteredEffectSourcePorts?
  catalog_queries : Array[NativeLocalEffectCatalogQuery]
  catalog_captures : Array[
    (@resident.ResidentOpenedSourceInput, @planning.QueryRequirement),
  ]
  restored_queries : Array[NativeRecoveredEffectQuery]
  sources : Array[@row_file.NativeRelationFileCapture]
  site_returns : Array[() -> Bool]
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
  source_failures : Array[@row_file.NativeRelationFileFailure]
  source_reads : Array[
    @checkpoint.EffectReadGate[@local.ClientInstalledSourceRead],
  ]
  captured_inputs : Array[@rows.RowCapturedInput]
  input_originals : Array[NativeLocalFileEffectSourceOriginal]
}

///|
pub fn NativeLocalFileEffectSources::new() -> NativeLocalFileEffectSources {
  {
    registered_site: None,
    catalog_queries: [],
    catalog_captures: [],
    restored_queries: [],
    sources: [],
    site_returns: [],
    returned_source_credentials: [],
    source_failures: [],
    source_reads: [],
    captured_inputs: [],
    input_originals: [],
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
  guard self.read_lifetime.is_live() &&
    acquisition.captured_inputs.is_empty() &&
    acquisition.catalog_captures.is_empty() &&
    acquisition.restored_queries.is_empty() &&
    model.claimed_model_resume() is Some(claim) &&
    model.request == self.first.request &&
    physical_equal(model.definition, self.first.definition) &&
    physical_equal(model.graph, self.model_graph()) else {
    return Err(BindingMismatch)
  }
  claim.restore_effect_queries(
    run,
    self.first.request,
    saved,
    self.first.materials,
    () => self.read_lifetime.is_live() && current(),
    query => {
      acquisition.restored_queries.push(query)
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
/// Retain the checked Source Read before the physical constructor can fail.
pub fn NativeLocalFileEffectSources::open(
  self : Self,
  compilation : NativeLocalEffectCompilation,
  run : @local.ClientInstalledManagedRun,
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  index : Int32,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @row_file.NativeRelationFileCapture,
  NativeLocalFileEffectSourceIssue,
] {
  guard compilation._retained_sources.get(index) is Some(selected) else {
    return Err(Route)
  }
  let slot = selected._retained_slot
  let prepared = compilation.materials.prepared
  let request = compilation.request
  let declaration = selected._retained_source._retained_declaration
  let capture = match
    @local.installed_effect_managed_source_input_kind(
      run, prepared, request, slot,
    ) {
    Ok(WholeSourceInput) => {
      let (read, source, acquisition, capacity) = match
        @local.begin_installed_effect_managed_whole_source_read(
          run, prepared, request, declaration, slot,
        ) {
        Ok(original) => original
        Err(issue) => return Err(Read(issue))
      }
      self.source_reads.push(@checkpoint.EffectReadGate::hold(read))
      self.input_originals.push(WholeEffectInput(source, acquisition))
      match selected._retained_reader {
        Rows(binding) =>
          binding.provider.open_managed_rows(
            arena,
            execution,
            declaration,
            read,
            WholeRows(capacity),
            "native-mock-records",
            binding._retained_selection,
            binding.limits,
            root_primitives?,
          )
        Files(_, listing) =>
          @row_file.prepare_native_managed_relation_file_listing_capture(
            arena,
            execution,
            read,
            capacity,
            listing,
            "native-mock-files",
            root_primitives?,
          )
      }
    }
    Ok(QuerySourceInput) => {
      guard selected._retained_reader is Rows(binding) else {
        return Err(Route)
      }
      let (read, _, acquisition, _) = match
        @local.begin_installed_effect_managed_source_read(
          run, declaration, slot,
        ) {
        Ok(original) => original
        Err(issue) => return Err(Read(issue))
      }
      self.source_reads.push(@checkpoint.EffectReadGate::hold(read))
      self.input_originals.push(
        QueryEffectInput(acquisition, selected._retained_bounds),
      )
      binding.provider.open_managed_rows(
        arena,
        execution,
        declaration,
        read,
        QueryRows(acquisition),
        "native-mock-records",
        binding._retained_selection,
        binding.limits,
        root_primitives?,
      )
    }
    Err(issue) => return Err(Read(issue))
  }
  match capture {
    Err(failure) => {
      self.source_failures.push(failure)
      Err(Physical(failure))
    }
    Ok(capture) => {
      self.sources.push(capture)
      Ok(capture)
    }
  }
}

///|
pub fn NativeLocalFileEffectSources::advance(
  self : Self,
  capture : @row_file.NativeRelationFileCapture,
) -> Result[Bool, @row_file.NativeRelationFileIssue] {
  match capture.advance(31) {
    Err(issue) => {
      self.source_failures.push(issue)
      Err(issue.issue())
    }
    Ok(done) => Ok(done)
  }
}

///|
pub fn NativeLocalFileEffectSources::retain_input(
  self : Self,
  capture : @row_file.NativeRelationFileCapture,
) -> Unit? {
  guard capture.capture() is Ok(original) &&
    @rows.row_capture_input(original) is Some(input) else {
    return None
  }
  self.captured_inputs.push(input)
  Some(())
}

///|
pub(all) suberror NativeLocalFileEffectAcquisitionIssue {
  SourceUnavailable
  Open(NativeLocalFileEffectSourceIssue)
  Advance(@row_file.NativeRelationFileIssue)
  InputUnavailable
  SiteRefused(NativeLocalSourceReadFailure)
  KeyedSource(NativeClientSourceWorkIssue)
  CatalogRefused(@resident.ResidentSourceComputeIssue)
}

///|
/// Capture each checked input under its original Run. Authorization brackets
/// the physical read, and progress observes that same attempt between quanta.
pub fn NativeLocalFileEffectSources::capture_all(
  self : Self,
  compilation : NativeLocalEffectCompilation,
  run : @local.ClientInstalledManagedRun,
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  authorize~ : (String, String) -> Unit raise,
  progress~ : () -> Unit raise,
  observe_open? : () -> Unit,
  open_in_request~ : (
    () -> @row_file.NativeRelationFileCapture raise NativeLocalFileEffectAcquisitionIssue,
  ) -> @row_file.NativeRelationFileCapture raise,
  with_request~ : (() -> Unit raise NativeLocalFileEffectAcquisitionIssue) -> Unit raise,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Unit raise {
  for index in 0..<compilation._retained_sources.length() {
    self.capture_at(
      compilation,
      run,
      index,
      arena,
      execution,
      authorize~,
      progress~,
      observe_open?,
      open_in_request~,
      with_request~,
      root_primitives?,
    )
  }
}

///|
fn NativeLocalFileEffectSources::capture_at(
  self : Self,
  compilation : NativeLocalEffectCompilation,
  run : @local.ClientInstalledManagedRun,
  index : Int32,
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  authorize~ : (String, String) -> Unit raise,
  progress~ : () -> Unit raise,
  observe_open? : () -> Unit,
  open_in_request~ : (
    () -> @row_file.NativeRelationFileCapture raise NativeLocalFileEffectAcquisitionIssue,
  ) -> @row_file.NativeRelationFileCapture raise,
  with_request~ : (() -> Unit raise NativeLocalFileEffectAcquisitionIssue) -> Unit raise,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Unit raise {
  guard compilation._retained_sources.get(index) is Some(selected) else {
    raise NativeLocalFileEffectAcquisitionIssue::SourceUnavailable
  }
  let resource = match selected._retained_reader {
    Rows(binding) => binding.view.resource
    Files(file, listing) => {
      guard file._retained_listings
        .iter()
        .find_first(pair => physical_equal(pair.0, listing))
        is Some((_, original)) else {
        raise NativeLocalFileEffectAcquisitionIssue::SourceUnavailable
      }
      original.listing.resource
    }
  }
  let connection = selected._retained_source._retained_connection
  authorize(connection, resource)
  let capture = open_in_request(() => {
    match
      self.open(compilation, run, arena, execution, index, root_primitives?) {
      Ok(capture) => capture
      Err(issue) => raise NativeLocalFileEffectAcquisitionIssue::Open(issue)
    }
  })
  let mut done = false
  let advance = () => {
    match self.advance(capture) {
      Ok(complete) => done = complete
      Err(issue) => raise NativeLocalFileEffectAcquisitionIssue::Advance(issue)
    }
  }
  progress()
  with_request(() => {
    // The first successful advance opens this occurrence's physical input.
    // The existing observation callback defers delivery until the Read returns.
    advance()
    if observe_open is Some(observe) {
      observe()
    }
  })
  while !done {
    progress()
    with_request(advance)
  }
  authorize(connection, resource)
  with_request(() => {
    guard self.retain_input(capture) is Some(_) else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
  })
}

///|
fn NativeLocalRelationOriginalAccess::require_registered_effect_current(
  self : Self,
  start : NativeClientWorkFirstStart,
  owner_current : () -> Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if !owner_current() {
    return Err(AuthorizationDenied)
  }
  // Credential reauthorization may already be in the Source Read. The same
  // access borrows that flight and uses the original claim between requests.
  self
  .require_start_current(start, observe_fresh_run=true)
  .map_err(issue => {
    match issue {
      AuthorizationDenied => NativeClientSourceWorkIssue::AuthorizationDenied
      Start(issue) => issue
      issue => OriginalOperation(issue)
    }
  })
}

///|
async fn[T] read_current_registered_effect_source(
  current : () -> Result[Unit, NativeClientSourceWorkIssue],
  read : async () -> T noraise,
) -> T raise NativeLocalDirectFileEffectIssue {
  if current() is Err(issue) {
    raise Authority(issue)
  }
  let original = read()
  if current() is Err(issue) {
    raise Authority(issue)
  }
  original
}

///|
/// Acquire each registered Query on the admitted Plan and retain its physical
/// return before the controlled operation returns the original Read.
async fn NativeLocalFileEffectWork::capture_registered_source(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  start : NativeClientWorkFirstStart,
  access : NativeLocalRelationOriginalAccess,
  namespace_id : String,
  physical : NativeLocalRegisteredEffectSourcePorts,
  source : NativeLocalEffectSiteSource,
  stopped : Ref[Bool],
  stop : () -> Unit,
  owner_current : () -> Bool,
) -> Unit raise Error {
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
  let ledger = match
    @local.installed_effect_source_acquisition_ledger(
      run,
      self._retained_prepared,
      request,
    ) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
  }
  let selected = { ..access, source: RegisteredEffectSources([source]), }
  let read_scope = selected.source_read_scope(grant => {
    self.acquisition.returned_source_credentials.push(grant)
  })
  let require_current = () => {
    selected.require_registered_effect_current(start, owner_current)
  }
  let observed = match
    operation.with_original_controlled_work(
      namespace_id,
      @host.client_request_authority_scope_cid(request),
      @publication.publication_contract_identity(self.first.definition),
      async fn() noraise {
        let read = async fn() noraise {
          let obtained = (physical.site.read)({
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
          obtained
        }
        Ok(read_current_registered_effect_source(require_current, read)) catch {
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
    raise NativeLocalFileEffectAcquisitionIssue::SiteRefused(issue)
  }
  guard observed.capture is Some(capture) &&
    @rows.row_capture_input(capture) is Some(input) else {
    raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  }
  self.acquisition.input_originals.push(original)
  self.acquisition.captured_inputs.push(input)
}

///|
async fn NativeLocalFileEffectWork::capture_catalog_sources(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  start : NativeClientWorkFirstStart,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  control_connection : String,
  authorize : (String, String) -> Unit raise,
  current : () -> Bool,
) -> Unit raise Error {
  let prepared = self._retained_prepared
  let request = self.first.request
  guard operation.registered_effect_original_access(
      start,
      policy,
      self.first.definition,
    )
    is Some(access) else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let ledger = match
    @local.installed_effect_source_acquisition_ledger(run, prepared, request) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
  }
  for index, selected in self.acquisition.catalog_queries {
    let (requirement, capacity) = match
      @local.installed_effect_managed_registered_query_capture(
        run, prepared, request, index,
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    guard selected.selection.val is Some((original, physical, _)) &&
      physical_equal(capacity, original) &&
      physical.matches_query_capacity(capacity) &&
      physical_equal(requirement, physical.requirement()) else {
      raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
    }
    let source = ResidentSourceRefs([selected.source_ref])
    let refused = Ref(None)
    let stopped = Ref(false)
    let live = () => !stopped.val && current()
    let observed : Result[Unit, Error] = operation.with_original_controlled_work(
      namespace_id,
      @host.client_request_authority_scope_cid(request),
      @publication.publication_contract_identity(self.first.definition),
      async fn() noraise {
        let acquired = physical
          .acquisition(
            ledger,
            @publication.publication_contract_identity(self.first.definition),
            live,
            authorize_start=Some(() => {
              // The reservation has no send right. Recheck the same Read
              // after yielding to the controlled operation and before opening.
              guard live() else { return false }
              match
                access.require_start_current(
                  start,
                  source~,
                  observe_fresh_run=true,
                ) {
                Ok(_) => true
                Err(issue) => {
                  refused.val = Some(issue)
                  false
                }
              }
            }),
          )
          .acquire_cooperative()
        let outcome : Result[Unit, Error] = match acquired {
          Ok(original) => {
            self.acquisition.site_returns.push(() => {
              original.release_borrowed_capture(ledger)
            })
            self.acquisition.catalog_captures.push((original, requirement))
            Ok(())
          }
          Err((issue, close)) => {
            self.acquisition.site_returns.push(close)
            let failure : Error = match refused.val {
              Some(original) =>
                NativeLocalDirectFileEffectIssue::Authority(
                  OriginalOperation(original),
                )
              None =>
                NativeLocalFileEffectAcquisitionIssue::CatalogRefused(issue)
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
      Ok(_) => ()
      Err(issue) => raise issue
    }
    authorize(control_connection, selected.source_ref)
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
pub fn NativeLocalFileEffectSources::return_reads(
  self : Self,
) -> Result[Unit, @local.ClientInstalledSourceReadIssue] {
  for read in self.source_reads {
    match
      read.release((original, _) => {
        @local.retire_installed_source_read(original).map(_ => true)
      }) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
pub fn NativeLocalFileEffectSources::release_capture_aliases(
  self : Self,
) -> Unit {
  self.registered_site = None
  self.sources.clear()
  self.sources.shrink_to_fit()
  self.captured_inputs.clear()
  self.captured_inputs.shrink_to_fit()
  self.input_originals.clear()
  self.input_originals.shrink_to_fit()
  self.catalog_captures.clear()
  self.catalog_captures.shrink_to_fit()
  self.restored_queries.clear()
  self.restored_queries.shrink_to_fit()
  self.catalog_queries.clear()
  self.catalog_queries.shrink_to_fit()
}

///|
/// Borrow the completed inputs for this Effect and attach them to its managed DAG.
pub fn NativeLocalEffectCompilation::open_file_effect_source_host(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  bound : @host.PreparedClientEffectRun,
  captured_inputs : Array[@rows.RowCapturedInput],
  catalog~ : Array[
    (@resident.ResidentOpenedSourceInput, @planning.QueryRequirement),
  ] = [],
  keyed~ : @host.ClientKeyedLookupInput? = None,
) -> Result[
  (
    @builtin.ConfiguredComputeHost[@strategy.RunIssue],
    @strategy.CapturedEffectRunDAG,
  ),
  @local.ClientInstalledManagedRunIssue,
] {
  guard self._retained_models.is_empty() else { return Err(ForeignOriginal) }
  let sources = match
    self.borrow_file_effect_captured_inputs(run, captured_inputs, catalog) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let opened = match keyed {
    Some(lookup) =>
      @local.open_installed_effect_managed_keyed_host(
        run, bound, sources, lookup,
      )
    None => @local.open_installed_effect_managed_host(run, bound, sources)
  }
  opened.bind(opened => {
    match opened {
      Some((host, captured, _)) => Ok((host, captured))
      None => Err(Unsupported)
    }
  })
}

///|
/// Lend the original physical input sequence to the checked Effect DAG.
fn NativeLocalEffectCompilation::borrow_file_effect_captured_inputs(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured_inputs : Array[@rows.RowCapturedInput],
  catalog : Array[
    (@resident.ResidentOpenedSourceInput, @planning.QueryRequirement),
  ],
  restored~ : Array[NativeRecoveredEffectQuery] = [],
) -> Result[
  Array[@execution_query.CapturedInputSource],
  @local.ClientInstalledManagedRunIssue,
] {
  let sources = []
  for input in captured_inputs {
    guard @rows.row_captured_input_source(input) is Some(source) else {
      return Err(ForeignOriginal)
    }
    sources.push(source)
  }
  if !restored.is_empty() {
    guard catalog.is_empty() &&
      captured_inputs.is_empty() &&
      @local.installed_effect_source_acquisition_ledger(
        run,
        self.materials.prepared,
        self.request,
      )
      is Ok(ledger) else {
      return Err(ForeignOriginal)
    }
    for index, query in restored {
      guard query.task == index &&
        physical_equal(query.ledger, ledger) &&
        @local.installed_effect_managed_registered_query_capture(
          run,
          self.materials.prepared,
          self.request,
          index,
        )
        is Ok((requirement, _)) &&
        physical_equal(requirement, query.requirement) &&
        @local.accounted_client_source_capture_source(query.capture)
        is Some(source) else {
        return Err(ForeignOriginal)
      }
      sources.push(source)
    }
  } else if !catalog.is_empty() {
    guard captured_inputs.is_empty() else { return Err(ForeignOriginal) }
    let ledger = match
      @local.installed_effect_source_acquisition_ledger(
        run,
        self.materials.prepared,
        self.request,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    for index, (original, requirement) in catalog {
      guard original.original_capture(ledger) is Ok((task, source, _)) &&
        task == index &&
        @local.installed_effect_managed_registered_query_capture(
          run,
          self.materials.prepared,
          self.request,
          index,
        )
        is Ok((selected, _)) &&
        physical_equal(requirement, selected) else {
        return Err(ForeignOriginal)
      }
      sources.push(source)
    }
  }
  Ok(sources)
}

///|
/// Advance the selected Effect on the captured graph under its managed Run.
pub fn NativeLocalEffectCompilation::drive_file_effect_tasks(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captured : @strategy.CapturedEffectRunDAG,
  current : () -> Bool,
  start_time~ : (() -> String)? = None,
) -> Result[@local.LocalValuesExecution, @local.LocalValuesExecutionFailure] {
  @local.execute_retained_effect_local_tasks_guarded(
    host,
    captured,
    256,
    100000,
    () => {
      current() &&
      @local.check_installed_effect_managed_run(
        run,
        self.materials.prepared,
        self.request,
      )
      is Ok(_) &&
      start_time
      .map(now => {
        @host.client_effect_run_start_current(
          self.allowed,
          self.definition,
          now(),
        )
      })
      .unwrap_or(true)
    },
  )
}

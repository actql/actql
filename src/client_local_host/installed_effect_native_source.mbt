///|
pub(all) enum ClientInstalledEffectRowCapacity {
  NoRowCapacity
  RowProviderCapacity(@execution.ExecutionCapacity)
  SiteListingReportCapacity(@execution.ExecutionCapacity)
}

///|
fn ClientInstalledEffectRowCapacity::query_capacity(
  self : Self,
) -> @execution.ExecutionCapacity? {
  match self {
    NoRowCapacity => None
    RowProviderCapacity(capacity) | SiteListingReportCapacity(capacity) =>
      Some(capacity)
  }
}

///|
/// Installation DATA only. The Plan binds these existing originals to each
/// checked direct occurrence; this description issues no read or resource.
/// The Row extent may quote a Site's listing report instead of a row provider.
enum ClientInstalledEffectSourceInput {
  InstalledEffectRowSource(
    @row_source_host.RowDeclaration,
    ClientInstalledEffectRowCapacity,
    @row_source_host.RowInputLimits?,
    @row_source_host.RowPageLimits?,
    InstalledWholeReader,
  )
  InstalledEffectRegisteredQuerySource(ClientRegisteredQuerySource)
}

///|
pub fn prepare_installed_effect_row_source_input(
  declaration : @row_source_host.RowDeclaration,
  capacity : ClientInstalledEffectRowCapacity,
  input_limits~ : @row_source_host.RowInputLimits? = None,
  projected_document~ : Bool = false,
) -> Result[ClientInstalledEffectSourceInput, ClientInstalledManagedRunIssue] {
  let file_page = if projected_document {
    guard capacity is RowProviderCapacity(_) && input_limits is Some(limits) else {
      return Err(ForeignOriginal)
    }
    Some(limits.page)
  } else {
    None
  }
  Ok(
    InstalledEffectRowSource(
      declaration,
      capacity,
      input_limits,
      file_page,
      WholeRows,
    ),
  )
}

///|
/// Keep the reader already admitted at this Effect Source's installation.
pub fn ClientInstalledEffectSourceInput::with_adopted_http_reader(
  self : Self,
  reader : InstalledHttpSourceReaderFactory,
) -> Self {
  match self {
    InstalledEffectRowSource(declaration, capacity, limits, page, _) =>
      InstalledEffectRowSource(
        declaration,
        capacity,
        limits,
        page,
        installed_http_whole_reader(reader),
      )
    InstalledEffectRegisteredQuerySource(_) => self
  }
}

///|
pub fn prepare_installed_effect_registered_query_source_input(
  source : ClientRegisteredQuerySource,
) -> Result[ClientInstalledEffectSourceInput, ClientInstalledManagedRunIssue] {
  if source.rows.source_ref.is_empty() {
    return Err(Unsupported)
  }
  Ok(InstalledEffectRegisteredQuerySource(source))
}

///|
// Whole inputs bind to the generated producer. Keep their checked route
// until all Query guards are known and the common Sequence has been built.
priv struct InstalledWholeBinding {
  stage : Int32
  ordinal : Int32
  original : @sourceviews.SourceAcquisition
  declaration : @row_source_host.RowDeclaration
  row_capacity : ClientInstalledEffectRowCapacity
  input_limits : @row_source_host.RowInputLimits
  projected : Bool
  reader : InstalledWholeReader
}

///|
priv enum InstalledEffectSourceBinding {
  EffectQueryInput(ClientInstalledCaptureCapacity)
  EffectWholeInput(InstalledWholeBinding)
}

///|
// Prepare each checked Query once. Row arrays remain compact and preserve
// their old order; captures retain the complete checked occurrence order.
fn prepare_installed_effect_source_inputs(
  prepared : @publication_host.PreparedClientEffectComputation,
  inputs : Array[ClientInstalledEffectSourceInput],
  query_contract : String,
  evidence_contract : String,
  contracts : ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences?,
  transport_execution : Array[Int64],
  invocation : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
) -> Result[
  (
    Array[@row_source_host.RowDeclaration],
    Array[@row_source_host.RowAcquisition],
    Array[ClientInstalledCaptureCapacity],
    Array[InstalledEffectSourceBinding],
  ),
  ClientInstalledManagedRunIssue,
] {
  let count = occurrences
    .map(value => {
      @publication_host.client_direct_acquisition_occurrence_count(value)
    })
    .unwrap_or(0)
  if inputs.length() != count || transport_execution.length() != count {
    return Err(ForeignOriginal)
  }
  if count == 0 {
    return Ok(([], [], [], []))
  }
  guard occurrences is Some(selected) &&
    installed_direct_occurrences_match_owner(selected, Effect(prepared)) &&
    @publication_host.client_direct_acquisition_occurrence_count(selected) ==
    count else {
    return Err(ForeignOriginal)
  }
  let declarations = []
  let acquisitions = []
  let captures = []
  let source_materials = []
  for index, input in inputs {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        selected, index,
      )
      is Some((stage, ordinal, _)) else {
      return Err(ForeignOriginal)
    }
    let selected_input = @publication_host.client_direct_acquisition_binding_at(
      selected, index,
    )
    if selected_input is Some(@publication_host.SupplyPort(_, _)) {
      let original = match
        @publication_host.prepare_client_effect_source_acquisition(
          prepared, stage, ordinal,
        ) {
        Ok(value) => value
        Err(issue) => return Err(SourceAcquisition(issue))
      }
      guard input
        is InstalledEffectRowSource(
          declaration,
          row_capacity,
          Some(input_limits),
          file_page,
          reader,
        ) else {
        return Err(Unsupported)
      }
      source_materials.push(
        EffectWholeInput({
          stage,
          ordinal,
          original,
          declaration,
          row_capacity,
          input_limits,
          projected: file_page is Some(_),
          reader,
        }),
      )
      continue
    }
    guard selected_input is Some(@publication_host.CaptureTask(_)) &&
      @publication_host.client_direct_acquisition_occurrence_subject(
        selected, index,
      )
      is Some(subject) else {
      return Err(ForeignOriginal)
    }
    let facts = @planning.selected_source_evidence_facts(subject.source)
    let registered_rows = match input {
      InstalledEffectRegisteredQuerySource(source) => {
        guard facts is Some(facts) && facts.source_ref == source.rows.source_ref else {
          return Err(ForeignOriginal)
        }
        Some(source.rows)
      }
      InstalledEffectRowSource(_, _, Some(limits), file_page, _) => {
        guard facts is Some(facts) else { return Err(ForeignOriginal) }
        Some({
          source_ref: facts.source_ref,
          max_rows: installed_query_max_rows(limits, file_page),
        })
      }
      InstalledEffectRowSource(_, _, None, _, _) => None
    }
    let requirement = match
      prepare_local_query_requirement_owned(
        Effect(prepared),
        stage,
        ordinal,
        contracts,
        values,
        fragment,
        ordered,
        registered_rows~,
        query_time=invocation,
      ) {
      Ok(value) => value
      Err(_) => return Err(Unsupported)
    }
    match input {
      InstalledEffectRowSource(declaration, capacity, read_limits, file_page, _) => {
        let acquisition = match
          @row_source_host.prepare_row_acquisition(
            declaration,
            requirement,
            query_contract,
            evidence_contract,
            read_limits~,
            file_query_page=file_page,
          ) {
          Ok(value) => value
          Err(_) => return Err(Unsupported)
        }
        let provider = capacity.query_capacity()
        let selected = match provider {
          None => installed_row_capture_capacity(acquisition)
          Some(_) =>
            if @row_source_host.row_acquisition_is_listing(acquisition) {
              installed_listing_row_capture_capacity(acquisition, provider)
            } else {
              installed_provider_row_capture_capacity(acquisition, provider)
            }
        }
        guard selected is Some(capacity) else { return Err(Unsupported) }
        declarations.push(declaration)
        acquisitions.push(acquisition)
        captures.push(capacity)
        source_materials.push(EffectQueryInput(capacity))
      }
      InstalledEffectRegisteredQuerySource(source) => {
        guard @planning.query_requirement_source(requirement).0 ==
          source.rows.source_ref else {
          return Err(ForeignOriginal)
        }
        guard installed_registered_query_capture_capacity(requirement, source)
          is Some(capacity) else {
          return Err(Unsupported)
        }
        captures.push(capacity)
        source_materials.push(EffectQueryInput(capacity))
      }
    }
  }
  Ok((declarations, acquisitions, captures, source_materials))
}

///|
fn plan_installed_effect_source_decisions(
  prepared : @publication_host.PreparedClientEffectComputation,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  bindings : Array[InstalledEffectSourceBinding],
) -> Result[
  @publication_host.ClientPlannedSourceDecisions,
  ClientInstalledManagedRunIssue,
] {
  plan_installed_capture_source_decisions(
    Effect(prepared),
    direct,
    bindings
    .iter()
    .map(input => {
      match input {
        EffectQueryInput(capacity) => InstalledQueryMaterial(capacity)
        EffectWholeInput(input) =>
          InstalledWholeMaterial(
            input.stage,
            input.original,
            input.input_limits,
            input.reader,
          )
      }
    }),
  )
}

///|
fn installed_effect_source_row_index(
  plan : ClientInstalledEffectManagedPlan,
  occurrence : Int32,
) -> Int32? {
  guard installed_effect_source_capture_index(plan, occurrence)
    is Some(capture_index) &&
    plan.captures.get(capture_index) is Some(capacity) &&
    capacity.original_input else {
    return None
  }
  let mut row = 0
  for index in 0..<capture_index {
    if plan.captures[index].original_input {
      row += 1
    }
  }
  Some(row)
}

///|
/// Borrow the same opaque native capture. Cross current once, then fence the
/// retained originals without calling a callback or manufacturing a Row read.
pub fn installed_effect_managed_registered_query_capture(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  occurrence : Int32,
) -> Result[
  (@planning.QueryRequirement, ClientInstalledCaptureCapacity),
  ClientInstalledManagedRunIssue,
] {
  guard owner.preparation is Some(PlannedEffectManaged(_, plan)) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    physical_equal(owner.request, request) &&
    installed_effect_source_capture_index(plan, occurrence)
    is Some(capture_index) &&
    plan.captures.get(capture_index) is Some(capacity) &&
    !capacity.original_input &&
    capacity.acquisition is None &&
    capacity.provider is None else {
    return Err(ForeignOriginal)
  }
  match require_installed_managed_run(owner) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard owner.preparation is Some(PlannedEffectManaged(_, original)) &&
    physical_equal(original, plan) &&
    physical_equal(owner.request, request) else {
    return Err(ForeignOriginal)
  }
  Ok((capacity.requirement, capacity))
}

///|
fn prepare_installed_effect_whole_source_capacity(
  prepared : @publication_host.PreparedClientEffectComputation,
  stage : Int32,
  ordinal : Int32,
  original : @sourceviews.SourceAcquisition,
  declaration : @row_source_host.RowDeclaration,
  contracts : ClientInstalledSequenceContracts,
  row_capacity : ClientInstalledEffectRowCapacity,
  input_limits : @row_source_host.RowInputLimits,
  transport_execution : Int64,
  sequences : Array[@execution.GeneratedSequence],
  projected_document~ : Bool = false,
) -> Result[ClientInstalledWholeSourceCapacity, ClientInstalledManagedRunIssue] {
  if transport_execution < 0L ||
    (
      !projected_document &&
      transport_execution < input_limits.page.max_bytes.to_int64()
    ) {
    return Err(Unsupported)
  }
  let graph = installed_managed_owner_graph(Effect(prepared))
  guard @publication_host.client_source_acquisition_matches_effect_program(
      prepared, stage, ordinal, original,
    ) &&
    @graph.graph_whole_source_ports(graph, original).next() is Some(receiving) &&
    @strategy.graph_task_owner(graph, receiving.consumer) is Some(owner) else {
    return Err(ForeignOriginal)
  }
  guard sequences.get(receiving.consumer) is Some(generated) &&
    physical_equal(@execution.generated_sequence_owner(generated), owner) else {
    return Err(ForeignOriginal)
  }
  let sequence = @execution.generated_prepared_sequence(generated)
  let acquisition = match
    @row_source_host.prepare_row_input_acquisition(
      original,
      @checked.source_identity(@strategy.graph_program(graph)),
      sequence,
      contracts.original.value.contracts,
      declaration,
      input_limits,
      listing_policy=Some(installed_source_listing_policy(graph)),
      projected_document~,
    ) {
    Ok(value) => value
    Err(_) => return Err(Unsupported)
  }
  let (provider, site_listing_report) = match row_capacity {
    NoRowCapacity => (None, false)
    RowProviderCapacity(capacity) => (Some(capacity), false)
    SiteListingReportCapacity(_) => (None, true)
  }
  if site_listing_report &&
    !@row_source_host.row_input_acquisition_is_listing(acquisition) {
    return Err(Unsupported)
  }
  match
    installed_whole_source_capture_capacity(
      original,
      acquisition,
      provider,
      listing_report=site_listing_report,
    ) {
    Some(value) => Ok(value)
    None => Err(Unsupported)
  }
}

///|
/// Borrow the exact retained complete input. No read/current callback occurs.
pub fn prepared_installed_effect_managed_whole_source(
  plan : ClientInstalledEffectManagedPlan,
  occurrence : Int32,
) -> Result[
  (
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  match prepared_installed_effect_saved_source_receiver(plan, occurrence) {
    Ok(RestoredWhole(source)) =>
      Ok((source.original, source.acquisition, source))
    _ => Err(ForeignOriginal)
  }
}

///|
/// Check the reader against the route already selected for this occurrence.
/// No new selection, provider installation, or permission is issued here.
pub fn ClientInstalledEffectManagedPlan::matches_row_reader(
  self : Self,
  slot : Int32,
  coordinates : (Int32, Int32, Int32),
  declaration : @row_source_host.RowDeclaration,
  provider : @execution.ExecutionCapacity,
) -> Bool {
  guard self.direct_occurrences is Some(direct) &&
    @publication_host.client_direct_acquisition_occurrence_at(direct, slot) ==
    Some(coordinates) else {
    return false
  }
  match self.whole_sources.get(slot) {
    Some(Some((selected, capacity))) =>
      physical_equal(selected, declaration) &&
      check_installed_whole_source_capacity(
        capacity,
        capacity.acquisition,
        provider,
      ) &&
      @row_source_host.check_row_input_acquisition_original(
        capacity.acquisition,
        declaration,
        capacity.original,
      )
      is Ok(_)
    Some(None) => {
      guard prepared_installed_effect_managed_source(self, slot)
        is Ok((selected, requirement, acquisition, capacity)) else {
        return false
      }
      physical_equal(selected, declaration) &&
      capacity.acquisition is Some(original) &&
      physical_equal(original, acquisition) &&
      installed_provider_row_capture_capacity_matches(
        capacity, acquisition, provider,
      ) &&
      @row_source_host.check_row_acquisition_original(
        acquisition, declaration, requirement,
      )
      is Ok(_)
    }
    None => false
  }
}

///|
fn installed_effect_source_capture_index(
  plan : ClientInstalledEffectManagedPlan,
  occurrence : Int32,
) -> Int32? {
  guard plan.whole_sources.get(occurrence) is Some(None) else { return None }
  let mut index = 0
  for slot in 0..<occurrence {
    if plan.whole_sources[slot] is None {
      index += 1
    }
  }
  Some(index)
}

///|
pub(all) enum ClientLocalQueryIssue {
  Sequences
  MissingStage
  Requirement(@publication_host.ClientQueryRequirementIssue)
}

///|
/// The selected reader lends its bound for one checked Source occurrence.
pub(all) struct ClientQueryRowBound {
  source_ref : String
  max_rows : Int32
}

///|
/// A projected document is bounded by its selected page. Other row
/// sources may span pages and retain the registered input bound.
pub fn installed_query_max_rows(
  limits : @row_source_host.RowInputLimits,
  file_query_page : @row_source_host.RowPageLimits?,
) -> Int32 {
  match file_query_page {
    Some(page) => page.max_rows
    None => limits.max_rows
  }
}

///|
// The same installed single-Query controls used by the real material/requirement
// issuers. Request construction uses their existing writer/collection inventory
// before entry; this is not another query policy or a Provider read allowance.
fn installed_local_query_material_limits() -> @planning.QueryMaterialLimits {
  {
    max_work: 1000000,
    max_fields: 100,
    max_parameters: 100,
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
  }
}

///|
/// The installed Local Host uses the same generated sequence for acquisition
/// checking and the later captured computation. This issues no provider grant.
pub fn prepare_local_query_requirement(
  prepared : @publication_host.PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  prepare_local_query_requirement_owned(
    Pure(prepared),
    stage,
    source_index,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    registered_rows~,
  )
}

///|
/// Prepare the original acquired input named by a reserved inventory slot.
/// The slot is in captured-task order, which need not be Stage order.
pub fn prepare_local_query_occurrence_requirement(
  prepared : @publication_host.PreparedClientProgram,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  slot : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
  invocation~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  guard @publication_host.client_direct_acquisition_occurrences_match_program(
    occurrences, prepared,
  ) else {
    return Err(Sequences)
  }
  guard @publication_host.client_direct_acquisition_occurrence_at(
      occurrences, slot,
    )
    is Some((stage, source_index, _)) else {
    return Err(MissingStage)
  }
  prepare_local_query_requirement_owned(
    Pure(prepared),
    stage,
    source_index,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    registered_rows~,
    query_time=invocation,
  )
}

///|
/// Finish an already selected Query occurrence using its original prefix.
/// This only binds construction data and authority stays on the original Read.
pub fn prepare_selected_local_query_occurrence_requirement(
  prepared : @publication_host.PreparedClientProgram,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  slot : Int32,
  query : @sourceviews.QueryAcquisition,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows : ClientQueryRowBound?,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  guard @publication_host.client_direct_acquisition_occurrences_match_program(
      occurrences, prepared,
    ) &&
    @publication_host.client_direct_acquisition_occurrence_subject(
      occurrences, slot,
    )
    is Some(subject) &&
    @context.program_identity_stage_requests(subject.owner, subject.stage)
    is Some(requests) &&
    physical_equal(requests, @sourceviews.query_acquisition_owner(query)) &&
    @sourceviews.query_acquisition_source_index(query) == subject.input &&
    prepare_client_selected_query_prefix(
      Pure(prepared),
      subject.stage,
      query,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      registered_rows,
      None,
    )
    is Some(sequence) else {
    return Err(Sequences)
  }
  prepare_local_query_requirement_from_prefix(
    Pure(prepared),
    sequence,
    query,
    registered_rows,
  )
}

///|
pub fn prepare_effect_local_query_requirement(
  prepared : @publication_host.PreparedClientEffectComputation,
  stage : Int32,
  source_index : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  prepare_local_query_requirement_owned(
    Effect(prepared),
    stage,
    source_index,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    registered_rows~,
  )
}

///|
/// Physical preparation retains the same admitted invocation as its capture
/// prefix. Missing or foreign context is never replaced by the legacy path.
pub fn prepare_local_query_requirement_at_query_time(
  prepared : @publication_host.PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  original : @publication_host.ClientQueryTimePreparation,
  request : @publication_host.ClientRequestIdentity,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  prepare_local_query_requirement_owned(
    Pure(prepared),
    stage,
    source_index,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    registered_rows~,
    query_time=Some((original, request)),
  )
}

///|
pub fn prepare_effect_local_query_requirement_at_query_time(
  prepared : @publication_host.PreparedClientEffectComputation,
  stage : Int32,
  source_index : Int32,
  original : @publication_host.ClientQueryTimePreparation,
  request : @publication_host.ClientRequestIdentity,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  prepare_local_query_requirement_owned(
    Effect(prepared),
    stage,
    source_index,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    registered_rows~,
    query_time=Some((original, request)),
  )
}

///|
fn prepare_local_query_requirement_owned(
  prepared : ClientLocalSequenceOwner,
  stage : Int32,
  source_index : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  if stage < 0 {
    return Err(MissingStage)
  }
  guard prepare_client_query_acquisition_prefix(
      prepared,
      stage,
      source_index,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      registered_rows~,
      query_time~,
    )
    is Some((sequence, query)) else {
    return Err(Sequences)
  }
  prepare_local_query_requirement_from_prefix(
    prepared, sequence, query, registered_rows,
  )
}

///|
fn prepare_local_query_requirement_from_prefix(
  prepared : ClientLocalSequenceOwner,
  sequence : @execution.GeneratedSequence,
  query : @sourceviews.QueryAcquisition,
  registered_rows : ClientQueryRowBound?,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  let limits = match installed_local_query_requirement_limits(query) {
    Ok(value) => value
    Err(issue) => return Err(Requirement(@publication_host.Requirement(issue)))
  }
  let rows = match
    installed_local_query_guard_rows(
      query,
      registered_rows,
      client_local_owner_sequence_limits(prepared).max_rows,
    ) {
    Some(value) => value
    None =>
      return Err(
        Requirement(@publication_host.Requirement(@planning.InvalidLimits)),
      )
  }
  let guards : @planning.QueryLogicalGuards = {
    max_rows: rows,
    // A materialized record must fit both axes. This is only a rejection
    // bound. The original Read meters traversal work separately and pays
    // for measured values, including any tighter physical limits.
    max_value_bytes: Int64::min(client_local_joint_byte_ceiling(), 2147483647L).to_int(),
  }
  @publication_host.prepare_client_query_requirement_from_acquisition(
    installed_managed_owner_graph(prepared),
    sequence,
    query,
    guards,
    limits,
  ).map_err(issue => Requirement(issue))
}

///|
/// A reader ceiling applies only to the admitted Source that supplied it.
fn installed_registered_source_rows(
  registered : ClientQueryRowBound,
  source_ref : String,
) -> Int32? {
  if registered.source_ref == source_ref && registered.max_rows >= 0 {
    Some(registered.max_rows)
  } else {
    None
  }
}

///|
// Select before QueryRequirement wire/CID construction from the SAME checked
// Direct request's original installed reader. This is a finite rejection bound,
// not observed DATA, capacity or permission. Other Sources keep their selection.
fn installed_local_query_guard_rows(
  query : @sourceviews.QueryAcquisition,
  registered_rows : ClientQueryRowBound?,
  fallback_rows : Int32,
) -> Int32? {
  guard @sourceviews.pipeline_request_at(
      @sourceviews.query_acquisition_owner(query),
      @sourceviews.query_acquisition_source_index(query),
    )
    is Some(@sourceviews.Direct(mode, _)) else {
    return None
  }
  guard @environment.source_request_file_listing(
      @sourceviews.selected_contract(@sourceviews.mode_input(mode)),
    )
    is Some(profile) &&
    @environment.file_listing_declared_limit(profile, "max_listing_items")
    is Some(rows) else {
    return match registered_rows {
      // A declaration-only acquisition has no installed reader profile.
      // Its original program still owns the materialized row domain.
      None => Some(fallback_rows)
      Some(bound) =>
        match @planning.query_acquisition_source_evidence_facts(query) {
          Some(facts) =>
            installed_registered_source_rows(bound, facts.source_ref)
          None => None
        }
    }
  }
  if rows < 0L || rows > 2147483647L {
    None
  } else {
    Some(rows.to_int())
  }
}

///|
// The same checked acquisition borrows the input/output schemas and request
// already admitted by this Program's Source/Environment. Their actual shape,
// not the private standard collection default, supplies the traversal bound.
// Other material policies and the full original issuers remain unchanged.
fn installed_local_query_requirement_limits(
  query : @sourceviews.QueryAcquisition,
) -> Result[@planning.QueryMaterialLimits, @planning.QueryRequirementIssue] {
  let limits = installed_local_query_material_limits()
  let pipeline = @sourceviews.query_acquisition_pipeline(query)
  guard @pipeline.schema_at(
      pipeline,
      @sourceviews.query_acquisition_input(query),
    )
    is Some(input) &&
    @pipeline.schema_at(pipeline, @sourceviews.query_acquisition_capture(query))
    is Some(output) &&
    @sourceviews.pipeline_request_at(
      @sourceviews.query_acquisition_owner(query),
      @sourceviews.query_acquisition_source_index(query),
    )
    is Some(@sourceviews.Direct(_, request)) else {
    return Err(InvalidQuery)
  }
  guard installed_local_query_field_bound(
      @schema.field_count(input),
      @schema.field_count(output),
      @sourceviews.parameterized_request_field_count(request),
    )
    is Some(fields) else {
    return Err(FieldLimit)
  }
  Ok({ ..limits, max_fields: fields, })
}

///|
// Scalar geometry only. A caller cannot issue a Query, Source or permission
// from these counts. Both schema traversals coexist; a request collection may
// be wider. Keep the former default as a conservative floor, not eligibility.
fn installed_local_query_field_bound(
  input : Int32,
  output : Int32,
  request : Int32,
) -> Int32? {
  guard input >= 0 && output >= 0 && request >= 0 else { return None }
  let schemas = input.to_int64() + output.to_int64()
  guard schemas <= 2147483647L else { return None }
  Some(
    Int32::max(
      installed_local_query_material_limits().max_fields,
      Int32::max(schemas.to_int(), request),
    ),
  )
}

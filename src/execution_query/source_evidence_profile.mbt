///|
/// Checked source metadata for one acquired Query. Physical capability,
/// observed schema, read view, freshness and current authority are supplied
/// by the Host after this logical selection.
pub struct QuerySourceEvidenceFacts {
  source_ref : String
  source_contract_cid : String
  carrier_schema_contract_cid : String
  source_data_policy_cid : String
  data_classification : String
  source_view_contract_cid : String
}

///|
/// Borrow logical Source identity from an already checked Source view.
/// The Host still supplies current authority and the physical registration.
pub fn selected_source_evidence_facts(
  selected : @acquisition.ResolvedInput,
) -> QuerySourceEvidenceFacts? {
  let catalog = @acquisition.catalog_owner(selected)
  let selected_item = @environment.source_request_member(
    @acquisition.selected_contract(selected),
  )
  let carriers = @environment.source_request_carriers(catalog)
  guard @environment.source_view_carrier(carriers, selected_item)
    is Some(carrier) else {
    return None
  }
  let schema = @environment.source_view_carrier_schema(carrier)
  let schema_cid = @environment.contract_identity(
      @environment.carrier_schema_envelope(schema),
    ).2
  let policies = @environment.value_contract_policies(
    @environment.source_view_shape_values(
      @environment.read_mode_shapes(@environment.carrier_schema_modes(carriers)),
    ),
  )
  guard @environment.source_view_policy(policies, selected_item)
    is Some(view_policy) else {
    return None
  }
  let data_policy = @environment.source_view_data_policy(view_policy)
  let data_policy_cid = @environment.contract_identity(
      @environment.data_policy_envelope(data_policy),
    ).2
  let classification = match @environment.data_classification(data_policy) {
    @environment.Public => "public"
    @environment.Internal => "internal"
    @environment.Confidential => "confidential"
    @environment.Restricted => "restricted"
    @environment.Unknown => "unknown"
  }
  Some({
    source_ref: @environment.data_policy_source(data_policy),
    source_contract_cid: @acquisition.selected_cid(selected),
    carrier_schema_contract_cid: schema_cid,
    source_data_policy_cid: data_policy_cid,
    data_classification: classification,
    source_view_contract_cid: @acquisition.selected_cid(selected),
  })
}

///|
/// Select the Source evidence profile from its original Catalog declaration.
/// This profile does not establish an observed schema or permit acquisition.
pub fn source_request_declares_query_receipt(
  requests : @acquisition.PipelineRequests,
  source_index : Int32,
) -> Result[Bool, @environment.SourceEvidenceMemberIssue] {
  guard @acquisition.pipeline_request_at(requests, source_index)
    is Some(@acquisition.Direct(mode, _)) &&
    @environment.read_mode_kind(@acquisition.mode_contract(mode)) ==
    @environment.SnapshotMode else {
    return Ok(false)
  }
  let selected = @acquisition.mode_input(mode)
  guard selected_source_evidence_facts(selected) is Some(facts) else {
    return Err(@environment.ContractMismatch("checked_source"))
  }
  let item = @environment.source_request_member(
    @acquisition.selected_contract(selected),
  )
  @environment.connector_source_declares_evidence(
    @environment.member_environment(item),
    source_evidence_selector(facts),
    query_evidence_contract_identity(),
  )
}

///|
fn source_evidence_selector(
  facts : QuerySourceEvidenceFacts,
) -> @environment.ConnectorSourceEvidenceSelector {
  {
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    source_view_contract_cid: facts.source_view_contract_cid,
    carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
  }
}

///|
let query_evidence_contract_cid : String = "sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"

///|
/// The admitted process-evidence contract's identity: the capability contract
/// a broad-receipt connector lists for its source evidence.
pub fn query_evidence_contract_identity() -> String {
  query_evidence_contract_cid
}

///|
pub fn selected_source_evidence_members(
  selected : @environment.SourceViewRequestContract,
  facts : QuerySourceEvidenceFacts,
) -> Result[
  @environment.ConnectorSourceEvidenceMembers,
  @environment.SourceEvidenceMemberIssue,
] {
  let environment = @environment.member_environment(
    @environment.source_request_member(selected),
  )
  @environment.select_connector_source_evidence_members(
    environment,
    source_evidence_selector(facts),
  )
}

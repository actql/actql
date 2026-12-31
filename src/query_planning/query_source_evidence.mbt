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
pub fn query_requirement_source_evidence_facts(
  requirement : QueryRequirement,
) -> QuerySourceEvidenceFacts? {
  let acquisition = @query.query_sequence_requirement(
    requirement.material.owner,
  )
  guard query_acquisition_source_evidence_facts(acquisition) is Some(facts) &&
    facts.source_contract_cid == requirement.source_contract_cid &&
    facts.source_ref == requirement.source_ref else {
    return None
  }
  Some(facts)
}

///|
/// Resolve logical Source evidence facts from the checked Catalog selection.
/// This requires no physical Query preparation and grants no acquisition I/O.
pub fn query_acquisition_source_evidence_facts(
  acquisition : @acquisition.QueryAcquisition,
) -> QuerySourceEvidenceFacts? {
  let requests = @acquisition.query_acquisition_owner(acquisition)
  guard @acquisition.pipeline_request_at(
      requests,
      @acquisition.query_acquisition_source_index(acquisition),
    )
    is Some(@acquisition.Direct(mode, _)) else {
    return None
  }
  let selected = @acquisition.mode_input(mode)
  if @environment.read_mode_kind(@acquisition.mode_contract(mode)) !=
    @environment.SnapshotMode {
    return None
  }
  selected_source_evidence_facts(selected)
}

///|
/// Resolve the keyed response Source from the original checked JOIN, not a
/// substitute Direct acquisition or a provider's returned metadata. These
/// static facts do not grant I/O or prove that a response has been captured.
pub fn keyed_source_evidence_facts(
  facts : @acquisition.KeyedSourceFacts,
) -> QuerySourceEvidenceFacts? {
  let join = @acquisition.keyed_source_join(facts)
  let selected = @acquisition.keyed_request_input(
    @acquisition.parameterized_keyed_request(
      @acquisition.keyed_join_request(join),
    ),
  )
  selected_source_evidence_facts(selected)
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
/// General Source input selection uses the same checked Catalog facts. It
/// neither derives a Query residual nor issues Query process evidence.
pub fn source_acquisition_evidence_facts(
  acquisition : @acquisition.SourceAcquisition,
) -> QuerySourceEvidenceFacts? {
  selected_source_evidence_facts(
    @acquisition.mode_input(@acquisition.source_acquisition_mode(acquisition)),
  )
}

///|
pub fn source_acquisition_evidence_members(
  acquisition : @acquisition.SourceAcquisition,
) -> Result[
  @environment.ConnectorSourceEvidenceMembers,
  @environment.SourceEvidenceMemberIssue,
] {
  guard source_acquisition_evidence_facts(acquisition) is Some(facts) else {
    return Err(@environment.ContractMismatch("checked_source"))
  }
  selected_source_evidence_members(
    @acquisition.selected_contract(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(acquisition)),
    ),
    facts,
  )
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
pub fn query_source_evidence_fact_values(
  facts : QuerySourceEvidenceFacts,
) -> Array[String] {
  [
    facts.source_ref,
    facts.source_contract_cid,
    facts.carrier_schema_contract_cid,
    facts.source_data_policy_cid,
    facts.data_classification,
    facts.source_view_contract_cid,
  ]
}

///|
/// Project the original six evidence values as the installed JS wire.
pub fn query_source_evidence_fact_values_fixed(
  facts : QuerySourceEvidenceFacts,
) -> FixedArray[String] {
  [
    facts.source_ref,
    facts.source_contract_cid,
    facts.carrier_schema_contract_cid,
    facts.source_data_policy_cid,
    facts.data_classification,
    facts.source_view_contract_cid,
  ]
}

///|
/// Select evidence from the same checked Catalog environment as the Query.
/// A caller cannot substitute an unrelated environment with matching names.
pub fn query_requirement_source_evidence_members(
  requirement : QueryRequirement,
) -> Result[
  @environment.ConnectorSourceEvidenceMembers,
  @environment.SourceEvidenceMemberIssue,
] {
  query_requirement_source_evidence_context(requirement).map(context => {
    context.1
  })
}

///|
/// Resolve the facts and members together from the original Query selection.
pub fn query_requirement_source_evidence_context(
  requirement : QueryRequirement,
) -> Result[
  (QuerySourceEvidenceFacts, @environment.ConnectorSourceEvidenceMembers),
  @environment.SourceEvidenceMemberIssue,
] {
  guard query_requirement_source_evidence_facts(requirement) is Some(facts) else {
    return Err(@environment.ContractMismatch("checked_source"))
  }
  let acquisition = @query.query_sequence_requirement(
    requirement.material.owner,
  )
  let requests = @acquisition.query_acquisition_owner(acquisition)
  guard @acquisition.pipeline_request_at(
      requests,
      @acquisition.query_acquisition_source_index(acquisition),
    )
    is Some(@acquisition.Direct(mode, _)) else {
    return Err(@environment.ContractMismatch("checked_source"))
  }
  let selected = @acquisition.selected_contract(@acquisition.mode_input(mode))
  selected_source_evidence_members(selected, facts).map(members => {
    (facts, members)
  })
}

///|
/// Keep the keyed Source's evidence members in the same admitted Catalog
/// environment as its request and response roles. Equal names in another
/// Connector environment are not a replacement for these checked members.
pub fn keyed_source_evidence_members(
  keyed : @acquisition.KeyedSourceFacts,
) -> Result[
  @environment.ConnectorSourceEvidenceMembers,
  @environment.SourceEvidenceMemberIssue,
] {
  guard keyed_source_evidence_facts(keyed) is Some(facts) else {
    return Err(@environment.ContractMismatch("checked_source"))
  }
  let join = @acquisition.keyed_source_join(keyed)
  let selected = @acquisition.selected_contract(
    @acquisition.keyed_request_input(
      @acquisition.parameterized_keyed_request(
        @acquisition.keyed_join_request(join),
      ),
    ),
  )
  selected_source_evidence_members(selected, facts)
}

///|
fn selected_source_evidence_members(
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

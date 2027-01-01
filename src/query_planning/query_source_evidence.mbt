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
  @query.selected_source_evidence_members(
    @acquisition.selected_contract(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(acquisition)),
    ),
    facts,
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
  @query.selected_source_evidence_members(selected, facts).map(members => {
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
  @query.selected_source_evidence_members(selected, facts)
}

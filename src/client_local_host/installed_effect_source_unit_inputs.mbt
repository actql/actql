///|
/// Same installed Plan/Request originals; no new acquisition or completed output.
pub fn prepare_installed_effect_direct_sources_publication(
  plan : ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  compilation : @publication_host.ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
) -> Result[
  @publication_host.ClientEffectDirectSourcesPublication,
  @publication.RunEvidenceValueIssue,
] {
  let (direct, originals) = match
    installed_effect_source_evidence_originals(
      plan,
      prepared,
      request,
      captures.length(),
      identities.length(),
      sources.length(),
      inputs.length(),
      max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication_host.prepare_client_effect_direct_sources_publication(
    prepared,
    compilation,
    admission,
    definition,
    direct,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority_scope_cid,
    data_policy_cid,
    capture_started_at,
    capture_completed_at,
    max_bytes,
    max_nodes,
    max_depth,
    retained_source_metadata~,
  )
}

///|
/// Both publication phases select the same installed originals and coverage.
fn installed_effect_source_evidence_originals(
  plan : ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  capture_count : Int32,
  identity_count : Int32,
  source_count : Int32,
  input_count : Int32,
  max_nodes : Int32,
) -> Result[
  (
    @publication_host.ClientDirectAcquisitionOccurrences,
    Array[@publication_host.ClientDirectSourceOriginal],
  ),
  @publication.RunEvidenceValueIssue,
] {
  let direct = match
    prepared_installed_effect_source_occurrences(plan, prepared, request) {
    Ok(Some(value)) => value
    _ => return Err(@publication.RunEvidenceReferenceMismatch("effect_run"))
  }
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  if count < 1 ||
    count > max_nodes ||
    capture_count != count ||
    identity_count != count ||
    source_count != count ||
    input_count != count {
    return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  let originals : Array[@publication_host.ClientDirectSourceOriginal] = []
  for slot in 0..<count {
    match prepared_installed_effect_managed_whole_source(plan, slot) {
      Ok((acquisition, _, _)) =>
        originals.push(@publication_host.WholeSourceOriginal(acquisition))
      Err(_) =>
        match prepared_installed_effect_managed_query_requirement(plan, slot) {
          Ok(requirement) =>
            originals.push(@publication_host.QuerySourceOriginal(requirement))
          Err(_) =>
            return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
        }
    }
  }
  Ok((direct, originals))
}

///|
/// Source-only Unit custody, without claiming unfinished Model observations.
pub fn prepare_installed_effect_source_unit_inputs(
  plan : ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  compilation : @publication_host.ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
) -> Result[
  @publication_host.ClientEffectSourceUnitInputs,
  @publication.RunEvidenceValueIssue,
] {
  let (direct, originals) = match
    installed_effect_source_evidence_originals(
      plan,
      prepared,
      request,
      captures.length(),
      identities.length(),
      sources.length(),
      inputs.length(),
      max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication_host.prepare_client_effect_source_unit_inputs(
    prepared,
    compilation,
    admission,
    definition,
    direct,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority_scope_cid,
    data_policy_cid,
    max_bytes,
    max_nodes,
    max_depth,
    retained_source_metadata~,
  )
}

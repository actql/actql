///|
/// Observe Result metadata on the original Saved Run and installed Store.
/// This never starts a delivery, admits a Named grant, or reads payload bytes.
pub fn[E] observe_local_node_values_run_availability(
  saved : @host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  at : String,
  max_results : Int32,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  fund_policy : (@host.ClientTaskPolicyConstructionStage) -> Bool,
  trusted_clock : (String) -> Bool,
  generation_current : (
    String,
    @payload.PublicationPayloadOwnership,
    String,
    @payload.PublicationPayloadGeneration,
  ) -> Bool,
  captured_retention : String?,
) -> Result[
  (String, @publication.PublicationContract),
  LocalSDKReadPayloadCodecIssue[E],
] {
  let max_results = owner.observed_result_limit(view, max_results)
  guard owner.finish_observed_commit(view) is Ok(_) &&
    owner.view_contract(view, 0) is Ok(definition) &&
    owner.view_contract(view, 2) is Ok(manifest) &&
    @publication.run_definition_run_id(definition) is Ok(run_id) &&
    @publication.manifest_result_names(manifest) is Ok(names) &&
    (!names.is_empty() || owner.effect_without_results(view)) &&
    names.length() <= max_results else {
    return Err(ChangedOriginal)
  }
  let policy = match saved.publication_policy_original() {
    None => None
    Some(wire) =>
      match
        @host.read_client_run_policy_originals(wire, fund=Some(fund_policy)) {
        Ok(bodies) =>
          bodies.get(0).map(@publication.captured_effect_dependency_body_cid)
        Err(_) => return Err(ChangedOriginal)
      }
  }
  let observations : Array[@publication.ResultAvailability] = []
  for name in names {
    let (_, materials) = match
      observe_node_values_sdk_read_materials(
        saved, owner, view, name, max_results, captured_retention,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Store(Preparation(issue)))
    }
    let material = materials.read
    if policy != Some(material.effective_data_policy_cid) {
      observations.push({
        name,
        state: @publication.Unavailable,
        reason: @publication.PolicyUnavailable,
      })
      continue
    }
    let availability = match
      @publication.result_read_availability(
        manifest,
        name,
        materials.retention,
        at,
      ) {
      Ok(value) => value
      Err(_) => return Err(ChangedOriginal)
    }
    let reclaimed_binding = if availability == "delete_due" {
      match observe_node_values_reclaimed_binding(owner, view, material, read) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    } else {
      None
    }
    let (binding, byte_count, observed) = match reclaimed_binding {
      Some(binding) => (binding, material.byte_count, None)
      None =>
        match
          read_node_values_sdk_payload_original(owner, view, material, read) {
          Ok(value) => (value.binding, value.generation.size, Some(value))
          Err(issue) => return Err(issue)
        }
    }
    let schema_key = material.result_schema_cid
    let schema = match
      read(@publication.PUBLICATION_STORE_SCHEMA_NAMESPACE, schema_key, 65536) {
      Err(issue) => return Err(Observation(issue))
      Ok(Some(row)) if row.key == schema_key &&
        row.revision == 0L &&
        row.body.length() <= 65536 =>
        @utf8.decode(row.body) catch {
          _ => return Err(ChangedOriginal)
        }
      _ => return Err(ChangedOriginal)
    }
    let facts : @publication.DeliveryPayloadFacts = {
      store_authority_cid: material.store_authority_cid,
      material_generation_cid: material.material_generation_cid,
      logical_result_cid: material.logical_result_cid,
      result_schema_cid: schema_key,
      ordering_evidence_cid: material.ordering_evidence_cid,
      codec_contract_cid: material.codec_contract_cid,
      result_fields: material.result_fields,
      result_schema_wire: schema,
      row_count: material.row_count,
      byte_count,
      physical_sha256: material.physical_sha256,
    }
    guard @publication.validate_durable_result_binding_facts(
        binding, facts, 65536, 8192, 64,
      )
      is Ok(_) &&
      @publication.result_retention_clock_contract_cid(materials.retention)
      is Ok(clock) else {
      return Err(ChangedOriginal)
    }
    if observed is Some(observed) {
      let payload_name = @payload.publication_payload_object_name(
        @payload.publication_payload_record_request(observed.record),
      )
      if !generation_current(
          @payload.publication_payload_allocation_name(observed.allocation),
          observed.directory,
          payload_name,
          observed.generation,
        ) {
        observations.push({
          name,
          state: @publication.Unknown,
          reason: @publication.StoreQueryFailed,
        })
        continue
      }
    }
    if !trusted_clock(clock) {
      observations.push({
        name,
        state: @publication.Unknown,
        reason: @publication.ClockUncertain,
      })
      continue
    }
    match availability {
      "available" =>
        observations.push({
          name,
          state: @publication.Available,
          reason: @publication.ConfirmedPresent,
        })
      "retention_expired" | "delete_due" =>
        observations.push({
          name,
          state: @publication.Unavailable,
          reason: @publication.RetentionExpired,
        })
      _ => return Err(ChangedOriginal)
    }
  }
  match
    @publication.issue_succeeded_run_state(
      run_id,
      at,
      names,
      observations,
      names.map(_ => at),
      65536,
      8192,
      64,
    ) {
    Ok(wire) => Ok((wire, manifest))
    Err(_) => Err(ChangedOriginal)
  }
}

///|
/// A reclaimed generation is an exact status observation only. It cannot
/// open a payload reader, and it never substitutes for a sealed live file.
fn[E] observe_node_values_reclaimed_binding(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  material : @publication.CommittedResultRead,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[@publication.PublicationContract?, LocalSDKReadPayloadCodecIssue[E]] {
  let key = material.material_generation_cid
  let row = match
    read(
      @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      key,
      @payload.publication_payload_record_transport_bytes,
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(Some(row)) if row.key == key => row
    Ok(_) => return Err(ChangedOriginal)
  }
  guard @payload.admit_observed_publication_payload_record(
      key,
      row.revision,
      row.body,
    )
    is Ok(durable) &&
    @payload.restore_durable_publication_payload_record(durable) is Ok(record) else {
    return Err(ChangedOriginal)
  }
  if !(@payload.publication_payload_record_state(record) is Reclaimed) {
    return Ok(None)
  }
  guard select_local_sdk_payload_binding(owner, view, material)
    is Ok((attempt, binding)) &&
    @host.committed_result_matches_payload_original(material, attempt, record) else {
    return Err(ChangedOriginal)
  }
  Ok(Some(binding))
}

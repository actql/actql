///|
fn registered_effect_recovery_cursor(
  wire : String,
  limits : @checkpoint.WireLimits,
  fund : (Int64, Int64) -> Bool,
) -> Result[@decode.Cursor, NativeLocalAdoptionIssue] {
  Ok(
    native_local_operator_settings_cursor(
      Some(fund),
      wire,
      max_input_bytes=limits.max_wire_bytes,
      max_nodes=limits.max_nodes,
    ),
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalInputNotAdmitted") =>
      Err(CustodyLost)
    _ => Err(ConfigurationLimit)
  }
}

///|
priv struct NativeRegisteredLinkedEffectRequests {
  source : NativeLocalLinkedEffectSource
  preview : @publication.EffectPreviewIdentity
  operation : String
  resource : String
  path : String
  rows : FixedArray[NativeRegisteredEffectSavedRequest]
}

///|
fn NativeLocalJournalCapture::bind_registered_effect_profile(
  self : Self,
  documents : NativeLocalAdoptedHttpsEffectDocuments,
  selected_effect : NativeRegisteredEffectRecoveryMember,
  evidence : NativeRegisteredEffectEvidence,
  recovery : @mock_review.EffectConnectorRecovery,
  rows : FixedArray[NativeRegisteredEffectRecoveryRow],
) -> Result[NativeRegisteredEffectProfileSelection, NativeLocalAdoptionIssue] {
  let linked = match documents.linked_source {
    None => None
    Some(source) => {
      let checked = self.with_current_adoption_material_in_original_read((
        host,
        _,
        operations,
      ) => {
        guard physical_equal(
            documents.settings_original,
            host.session.settings.original,
          ) &&
          host.session.linked_effect_sources.any(original => {
            physical_equal(original, source)
          }) &&
          documents.selected.select_originals(host.session.settings)
          is Some((profile, _, _)) else {
          return Err(CustodyLost)
        }
        guard operations.reads.http_effect_original_funding() is Some(fund) else {
          return Err(ConfigurationLimit)
        }
        bind_registered_linked_requests(
          source, selected_effect, evidence, recovery, rows, profile, fund,
        )
      })
      match checked {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
  }
  Ok({
    documents,
    saved_member: selected_effect,
    requests: match linked {
      Some(value) => BoundLinkedRequests(value)
      None => InstalledProfileRequests
    },
  })
}

///|
fn bind_registered_linked_requests(
  linked : NativeLocalLinkedEffectSource,
  saved : NativeRegisteredEffectRecoveryMember,
  evidence : NativeRegisteredEffectEvidence,
  recovery : @mock_review.EffectConnectorRecovery,
  rows : FixedArray[NativeRegisteredEffectRecoveryRow],
  profile : NativeLocalSelectedFile,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredLinkedEffectRequests, NativeLocalAdoptionIssue] {
  let prefix = "connector://" + linked.connector_id + "/"
  guard @http_effects.select_installed_http_effect_mapping(
      linked.registration,
      saved.kind,
      saved.target,
    )
    is Some((operation, LinkedMutation(registration))) &&
    registration.original is Publication(mutation) &&
    saved.kind == "update" &&
    saved.matches_preview(
      evidence.invocation,
      evidence.preview,
      evidence.preview_original,
      0,
    ) &&
    saved.target.has_prefix(prefix) &&
    recovery.kind == mutation.recovery_kind else {
    return Err(CustodyLost)
  }
  let resource = saved.target.unsafe_substring(
    start=prefix.length(),
    end=saved.target.length(),
  )
  let profile = match local_operator_http_effect_cursor(profile.body, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let source = match local_operator_http_effect_cursor(linked.profile, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mapping = match
    registered_linked_mapping(
      linked,
      mutation,
      saved,
      evidence.materials,
      profile,
      source,
      resource,
    ) {
    Some(value) => value
    None => return Err(CustodyLost)
  }
  let recovery = match
    registered_effect_recovery_cursor(recovery.wire, evidence.wire_limits, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard (mutation.recovery_rows)(
      recovery,
      saved.binding_cid,
      saved.effect_id,
      rows.length(),
    )
    is Some(requests) else {
    return Err(CustodyLost)
  }
  let count = rows.length().to_int64()
  let retained = operator_metadata_price(
    operator_metadata_units(2L + 2L * count, 8L + 6L * count, 0L, 0L),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  guard fund(retained, retained) else { return Err(ConfigurationLimit) }
  let site = linked.original_site
  let binding : @installed_effect.InstalledEffectMutationBinding = {
    connector_id: linked.connector_id,
    origin: site.origin,
    selection: {
      resource,
      mapping_ref: saved.mapping,
      mapping_cid: saved.mapping_cid,
    },
  }
  let bound = Array(capacity=rows.length())
  for ordinal, row in rows {
    guard row.guard_version_cid is Some(_) &&
      @publication.effect_preview_ordered_row_intended_value_wire(
        evidence.preview,
        0,
        ordinal,
      )
      is Some(value_wire) &&
      @publication.effect_preview_ordered_row_correlation_wire(
        evidence.preview,
        0,
        ordinal,
      )
      is Some(selector_wire) &&
      @decode.element_at(requests, row.source_index).bind(
        installed_mutation_recovery_row,
      )
      is Some((wire, target_recovery_wire)) else {
      return Err(CustodyLost)
    }
    let cursor = match
      registered_effect_recovery_cursor(wire, evidence.wire_limits, fund) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard (mutation.bind_row)(mapping, cursor, binding, linked.site_scope, {
        value_wire,
        selector_wire,
        dispatch_key_cid: row.dispatch_key_cid,
        target_recovery_wire,
        saved_request_wire: Some(wire),
      })
      is Some(request) else {
      return Err(CustodyLost)
    }
    bound.push({
      value_wire,
      selector_wire,
      dispatch_key_cid: row.dispatch_key_cid,
      logical_cid: request.logical_cid,
      request_cid: request.request_cid,
      body: request.body,
    })
  }
  Ok({
    source: linked,
    preview: evidence.preview,
    operation,
    resource,
    path: (mutation.mapping_path)(mapping),
    rows: FixedArray::from_array(bound),
  })
}

///|
fn registered_linked_mapping(
  linked : NativeLocalLinkedEffectSource,
  mutation : @http_effects.InstalledLinkedPublicationMutation,
  saved : NativeRegisteredEffectRecoveryMember,
  materials : @host.ClientEffectRunMaterials,
  profile : @decode.Cursor,
  source : @decode.Cursor,
  resource : String,
) -> @installed_effect.InstalledLinkedEffectMapping? {
  let candidate = @host.prepared_client_effect_computation_candidate(
    materials.prepared,
  )
  let environment = @checked.effect_program_static_environment(candidate)
  let count = @environment.member_count(environment, MappingContracts)
  for index in 0..<count {
    guard @environment.member_at(environment, MappingContracts, index)
      is Some(mapping) else {
      continue
    }
    let mapping = @environment.member_body(mapping)
    guard @decode.open_object(mapping) is Ok(fields) &&
      epoch_text(fields, "mapping_contract_cid") == Some(saved.mapping_cid) &&
      epoch_text(fields, "mapping_ref") == Some(saved.mapping) &&
      epoch_text(fields, "target_ref") == Some(saved.target) else {
      continue
    }
    return (mutation.mapping)(
      profile,
      source,
      mapping,
      linked.connector_id,
      resource,
    )
  }
  None
}

///|
/// At physical entry compare the loaned operation facts. The authenticated
/// recovery and Preview were already compared under the original Read.
fn NativeRegisteredLinkedEffectRequests::matches(
  self : Self,
  linked : NativeLocalLinkedEffectSource,
  row : NativeRegisteredEffectHttpRow,
  ordinal : Int32,
) -> Bool {
  let site = linked.original_site
  physical_equal(self.source, linked) &&
  row.registration == linked.registration &&
  @http_effects.installed_http_effect_operation(
    linked.registration,
    self.operation,
  )
  is Some(LinkedMutation(registration)) &&
  registration.original is Publication(mutation) &&
  (mutation.transports)(
    row.revision,
    row.operation.operation,
    row.request.verb,
    row.operation.request_headers,
    row.operation.response_headers,
  ) &&
  row.connection == site.connection &&
  row.resource == self.resource &&
  row.authority == site.authority &&
  row.operation.resource_origin == site.origin &&
  row.operation.credential == SecretFile(site.credential_environment) &&
  row.request.operation == row.operation.operation &&
  row.request.physical_method() == Some(row.operation.verb) &&
  row.request.path == row.operation.path &&
  row.request.path == self.path &&
  self.rows.get(ordinal) is Some(original) &&
  original.dispatch_key_cid == row.dispatch_key_cid &&
  original.request_cid == row.request_cid &&
  original.body == row.request.body
}

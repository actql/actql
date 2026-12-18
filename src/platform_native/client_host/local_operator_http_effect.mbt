///|
/// The exact nonsecret installation inputs for a current Operator Run. These
/// are configuration originals; the Effect's existing policy, claim and
/// dispatch Write still decide whether a request can be sent.
pub struct NativeLocalOperatorHttpEffectOriginal {
  run : NativeClientOriginalRunSelection
  profile : (Bytes, String)
  site : (Bytes, String)
  publication : (Bytes, String)
  issuer : String?
}

///|
pub fn NativeLocalOperatorHttpEffectOriginal::selected_files(
  self : Self,
) -> ((Bytes, String), (Bytes, String), (Bytes, String)) {
  (self.profile, self.site, self.publication)
}

///|
pub fn NativeLocalOperatorHttpEffectOriginal::run(
  self : Self,
) -> NativeClientOriginalRunSelection {
  self.run
}

///|
fn local_http_effect_files_selected(
  names : Array[String],
  effect : NativeLocalHttpEffectFiles,
) -> Bool {
  let selected = [effect.profile, effect.site, effect.publication]
  let allowed = name => {
    name != "host.json" && local_adoption_name(name) && names.contains(name)
  }
  effect.profile != effect.site &&
  effect.profile != effect.publication &&
  effect.site != effect.publication &&
  selected.all(allowed) &&
  (match effect.issuer {
    None => true
    Some(issuer) => allowed(issuer) && !selected.contains(issuer)
  })
}

///|
fn local_operator_http_effect_file(
  installation_files : Array[String],
  source_path : String,
  path : String,
) -> String? {
  installation_files.iter().find_first(name => path == source_path + "/" + name)
}

///|
fn local_operator_http_effect_references(
  profile : Bytes,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[(String, String)?, NativeLocalAdoptionIssue] {
  local_operator_http_effect_cursor(profile, fund).map(cursor => {
    @salesforce_host.salesforce_effect_profile_references(cursor, account)
  })
}

///|
fn local_operator_http_effect_cursor(
  body : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[@decode.Cursor, NativeLocalAdoptionIssue] {
  let size = body.length().to_int64()
  let input = local_account_file_read_construction(size, false).execution
  guard local_account_construction_cost(input) is Some(bytes) && fund(0L, bytes) else {
    return Err(ConfigurationLimit)
  }
  try {
    let wire = @utf8.decode(body)
    Ok(
      native_local_operator_settings_cursor(
        Some(fund),
        wire,
        max_input_bytes=65536,
        max_nodes=8192,
      ),
    )
  } catch {
    NativeLocalOperatorSettingsIssue(_) => Err(ConfigurationLimit)
    _ => Err(Encoding)
  }
}

///|
fn local_operator_http_effect_origins_match(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard settings.files.iter().find_first(file => file.name == effect.profile)
    is Some(profile) else {
    return Err(CustodyLost)
  }
  let fund = (retained, execution) => {
    prepare({
      retained: {
        ..local_account_construction_zero,
        owned_wire_bytes: retained,
      },
      execution: {
        ..local_account_construction_zero,
        owned_wire_bytes: execution,
      },
    })
  }
  local_operator_http_effect_references(profile.body, account, fund).bind(views => {
    guard views is Some((site_path, publication_path)) &&
      site_path == source_path + "/" + effect.site &&
      publication_path == source_path + "/" + effect.publication else {
      return Err(CustodyLost)
    }
    Ok(())
  })
}

///|
/// Resolve the requested profile and its references solely against the files
/// admitted by this Operator's current original Read. It is not a filesystem
/// lookup, a new manifest or a way to authorize a Run from configuration.
pub fn NativeLocalJournalCapture::read_adopted_operator_http_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path : String,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard self.retained_operator_settings() is Some((settings, _)) &&
      settings.effect_http_installation is Some(effect) &&
      settings.principal == policy.principal &&
      settings.connection == policy.connection &&
      policy.current_in_original_read(self, None, false) &&
      local_operator_http_effect_file(
        settings.installation_files,
        host.session.source_path,
        profile_path,
      )
      is Some(profile_name) &&
      profile_name == effect.profile &&
      host.session.settings.files
      .iter()
      .find_first(file => file.name == profile_name)
      is Some(profile) else {
      return Err(CustodyLost)
    }
    guard operations.reads.before_metadata_construction is Some(prepare) else {
      return Err(ConfigurationLimit)
    }
    let fund = (retained, execution) => {
      let peak = Int64::max(retained, execution)
      let raw = if @resources.has_managed_allocator_placement() {
        peak
      } else {
        0L
      }
      prepare(retained, peak, raw) is Ok(_)
    }
    let profile_body = profile.body
    let views = match
      local_operator_http_effect_references(
        profile_body,
        host.session.source_body,
        fund,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard views is Some((site_path, publication_path)) &&
      local_operator_http_effect_file(
        settings.installation_files,
        host.session.source_path,
        site_path,
      )
      is Some(site_name) &&
      local_operator_http_effect_file(
        settings.installation_files,
        host.session.source_path,
        publication_path,
      )
      is Some(publication_name) &&
      site_name == effect.site &&
      publication_name == effect.publication &&
      host.session.settings.files
      .iter()
      .find_first(file => file.name == site_name)
      is Some(site) &&
      host.session.settings.files
      .iter()
      .find_first(file => file.name == publication_name)
      is Some(publication) else {
      return Err(CustodyLost)
    }
    let run = match
      host.lookup_submitted_run_original_by_id_with_operations(
        self.crypto,
        settings.principal,
        settings.connection,
        run_id,
        operations~,
        capture=Some(self),
      ) {
      Ok(value) => value
      Err(Journal(issue)) => return Err(Journal(issue))
      Err(_) => return Err(CustodyLost)
    }
    guard policy.current_in_original_read(self, Some(run.request), false) else {
      return Err(CustodyLost)
    }
    Ok({
      run,
      profile: (profile_body, profile.content_cid),
      site: (site.body, site.content_cid),
      publication: (publication.body, publication.content_cid),
      issuer: effect.issuer,
    })
  })
}

///|
/// Resolve each member of the same checked Program. The mapping reference,
/// CID and operation are checked before a physical port can be constructed.
fn operator_salesforce_publication_matches_program(
  restored : @salesforce_host.SalesforceEffectPublication,
  prepared : @host.PreparedClientEffectComputation,
) -> Bool {
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  guard restored.matches_environment(
    @checked.effect_program_static_environment(candidate),
  ) else {
    return false
  }
  let headers = @checked.effect_program_static_headers(candidate)
  let count = @syntax.effect_header_count(headers)
  if count < 1 || count > 16 {
    return false
  }
  for index in 0..<count {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    guard @host.client_effect_member_descriptor(
        prepared,
        @syntax.effect_header_stage(header),
        @syntax.effect_header_id(header),
        10000,
      )
      is Ok((_, _, kind, _, reference, cid, Some(_), _, _)) &&
      restored.mapping(reference, cid) is Some(mapping) else {
      return false
    }
    match (kind, mapping.operation) {
      ("create", @catalog.WriteCreate)
      | ("update", @catalog.WriteUpdateById)
      | ("upsert", @catalog.WriteUpsertByExternalId(_)) => ()
      _ => return false
    }
  }
  true
}

///|
/// Reconstruct the connector's admitted mapping before preparing its request.
/// The same captured Read supplies the exact Operator files and Run. This
/// operation is read-only. The caller must reacquire each row's own current
/// authorization and acknowledged dispatch through the existing Effect owner.
pub fn NativeLocalJournalCapture::restore_operator_salesforce_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path : String,
  materials : @host.ClientEffectRunMaterials,
) -> Result[
  @salesforce_host.SalesforceEffectPublication,
  NativeLocalAdoptionIssue,
] {
  let original = match
    self.read_adopted_operator_http_effect_in_original_read(
      policy, run_id, profile_path,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let run = original.run
  guard materials.request is Some(request) &&
    @host.client_request_identity_relation(request, run.request)
    is @host.SameRequest &&
    @host.prepared_client_effect_request_scope(materials.prepared, run.request)
    is Ok(_) &&
    @publication.publication_contract_identity(materials.run_definition) ==
    @publication.publication_contract_identity(run.definition) &&
    @host.bind_client_effect_compiled_run(
      materials.prepared,
      materials.allowed,
      run.definition,
    )
    is Ok(_) else {
    return Err(CustodyLost)
  }
  self.with_current_adoption_material_in_original_read((_, _, operations) => {
    guard operations.reads.before_metadata_construction is Some(prepare) else {
      return Err(ConfigurationLimit)
    }
    let fund = (retained, execution) => {
      let peak = Int64::max(retained, execution)
      let raw = if @resources.has_managed_allocator_placement() {
        peak
      } else {
        0L
      }
      prepare(retained, peak, raw) is Ok(_)
    }
    local_operator_http_effect_cursor(original.site.0, fund).bind(site_cursor => {
      guard @salesforce_host.decode_salesforce_effect_site(site_cursor, policy.principal)
        is Some((site, _, _)) else {
        return Err(CustodyLost)
      }
      local_operator_http_effect_cursor(original.profile.0, fund).bind(profile => {
        local_operator_http_effect_cursor(original.publication.0, fund).bind(publication => {
          let restored = @salesforce_host.restore_salesforce_effect_publication(
            site,
            profile,
            publication,
            @host.prepared_client_effect_computation_environment_cid(
              materials.prepared,
            ),
            { max_bytes: 4000000, max_nodes: 400000, max_depth: 64, },
            { max_bytes: 400000, max_nodes: 40000, max_depth: 64, },
            quote => {
              fund(
                @execution.execution_capacity_retained_bytes(quote),
                @execution.execution_capacity_execution_bytes(quote),
              )
            },
          ) catch {
            @salesforce_host.SalesforceEffectPublicationCapacity =>
              return Err(ConfigurationLimit)
            _ => return Err(CustodyLost)
          }
          guard operator_salesforce_publication_matches_program(
              restored,
              materials.prepared,
            ) &&
            policy.current_in_original_read(self, Some(run.request), false) else {
            return Err(CustodyLost)
          }
          Ok(restored)
        })
      })
    })
  })
}

///|
fn bind_operator_salesforce_effect_http(
  selected : NativeLocalOperatorHttpEffectOriginal,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  principal : String,
  request : @catalog.SingleWriteRequest,
  observation : @catalog.CatalogObservation,
  max_identity_bytes : Int32,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeOperatorEffectHttpTarget, NativeClientRunJournalIssue] {
  guard observation.binding is @catalog.SiteCatalog(binding) else {
    return Err(AuthorizationDenied)
  }
  guard @publication.effect_preview_ordered_row_identity(
      preview, member_index, row_index,
    )
    is Some(row_cid) &&
    @publication.effect_preview_row_index(preview, member_index, row_cid)
    is Some(change) &&
    @publication.effect_preview_member_kind(preview, member_index) ==
    Some(@catalog.single_write_request_effect_kind(request)) &&
    @catalog.single_write_request_cid(
      request,
      binding.resource_origin,
      max_identity_bytes,
    )
    is Ok(request_cid) &&
    (@salesforce_host.single_write_request_matches_preview_footprint(
      preview, member_index, change, request, max_identity_bytes,
    ) catch {
      _ => false
    }) else {
    return Err(ChangedIntent)
  }
  let site_file = match
    local_operator_http_effect_cursor(selected.site.0, fund) {
    Ok(value) => value
    Err(ConfigurationLimit) => return Err(CapacityExceeded)
    Err(_) => return Err(CustodyLost)
  }
  guard @salesforce_host.decode_salesforce_effect_site(site_file, principal)
    is Some((site, authority, api_version)) &&
    @salesforce_host.site_binding_matches(site, binding) &&
    request.api_version == api_version else {
    return Err(AuthorizationDenied)
  }
  Ok({
    authority,
    registration: binding.connector_registration,
    revision: binding.connector_revision,
    resource: @catalog.single_write_request_resource(request),
    origin: site.resource_origin,
    invocation_cid: binding.run_invocation_cid,
    request_cid,
    project: () => {
      let http = match
        @catalog.authorize_single_write_http(
          request,
          observation,
          site.org_id,
          {
            operation: @catalog.single_write_request_grant_operation(request),
            namespace_id: site.namespace_id,
            principal,
            environment: site.environment,
            site_key: site.site_key,
            site_generation: site.site_generation,
            connector_registration: binding.connector_registration,
            connector_revision: binding.connector_revision,
            resource_origin: site.resource_origin,
            run_invocation_cid: binding.run_invocation_cid,
            dispatch_request_cid: binding.dispatch_request_cid,
          },
        ) {
        Ok(value) => value
        Err(_) => return Err(AuthorizationDenied)
      }
      guard http.body is Some(body) else { return Err(CapacityExceeded) }
      Ok({
        operation: http.operation,
        verb: http.verb,
        path: http.path,
        body,
      })
    },
  })
}

///|
/// Bind the installed Salesforce request to the common approved HTTP driver.
pub async fn[Cause] NativeLocalEffectResumeOriginal::drive_operator_approved_salesforce_http(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path : String,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  request : @catalog.SingleWriteRequest,
  observation : @catalog.CatalogObservation,
  max_identity_bytes : Int32,
  max_response_bytes : Int32,
  installed_operation : @credential_resource.NativeCredentialOperation,
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
) -> Result[
  @effect.EffectSendClaim[
    NativeClientEffectHttpObservation[
      @credential_resource.NativeLocalCredentialExchangeIssue[Cause],
    ],
    @effect.EffectLedgerEntry?,
  ],
  NativeLocalInitialHostAttestationIssue,
] {
  self.drive_operator_approved_effect_http(
    policy,
    run_id,
    profile_path,
    member_index,
    row_index,
    locator,
    key,
    basis,
    (selected, preview, fund) => {
      bind_operator_salesforce_effect_http(
        selected,
        preview,
        member_index,
        row_index,
        self.principal,
        request,
        observation,
        max_identity_bytes,
        fund,
      )
    },
    max_response_bytes,
    installed_operation,
    exchange,
    unsent,
  )
}

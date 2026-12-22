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
  missing_target_read : @catalog.RegisteredMissingTargetRead?
  priv custody : NativeLocalOperatorHttpEffectCustody
}

///|
priv enum NativeOperatorEffectProfile {
  OperatorProfilePath(String?)
  AdoptedRegisteredProfile(
    NativeRegisteredEffectProfileSelection,
    NativeLocalSavedEffectApprovalOriginal,
    NativeRegisteredEffectHttpRow,
    Int32,
  )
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
fn local_operator_http_effect_file(
  installation_files : Array[String],
  source_path : String,
  path : String,
) -> String? {
  installation_files.iter().find_first(name => path == source_path + "/" + name)
}

///|
fn select_local_operator_http_effect_profile(
  effects : Array[NativeLocalHttpEffectFiles],
  installation_files : Array[String],
  source_path : String,
  profile_path : String?,
) -> NativeLocalHttpEffectFiles? {
  match profile_path {
    Some(path) =>
      local_operator_http_effect_file(installation_files, source_path, path).bind(name => {
          effects.iter().find_first(effect => effect.profile == name)
        },
      )
    None =>
      match effects {
        [effect] => Some(effect)
        _ => None
      }
  }
}

///|
fn local_operator_http_effect_cursor(
  body : Bytes,
  fund : (Int64, Int64) -> Bool,
  max_input_bytes~ : Int32 = 65536,
  max_nodes~ : Int32 = 8192,
  invalid_document~ : NativeLocalAdoptionIssue = ConfigurationLimit,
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
        max_input_bytes~,
        max_nodes~,
      ),
    )
  } catch {
    NativeLocalOperatorSettingsIssue("LocalInputNotAdmitted") =>
      Err(invalid_document)
    NativeLocalOperatorSettingsIssue(_) => Err(ConfigurationLimit)
    _ => Err(Encoding)
  }
}

///|
fn select_local_operator_linked_effect_source(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[NativeLocalLinkedEffectSource?, NativeLocalAdoptionIssue] {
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
  select_local_operator_http_effect_originals(
    effect, settings, source_path, account, fund,
  ).map(selection => selection.custody.linked_source())
}

///|
/// Resolve the requested profile and its references solely against the files
/// admitted by this Operator's current original Read. It is not a filesystem
/// lookup, a new manifest or a way to authorize a Run from configuration.
pub fn NativeLocalJournalCapture::read_adopted_operator_http_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path? : String,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalAdoptionIssue] {
  self.read_selected_operator_http_effect_in_original_read(
    policy,
    run_id,
    OperatorProfilePath(profile_path),
  )
}

///|
fn NativeLocalJournalCapture::read_selected_operator_http_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  selection : NativeOperatorEffectProfile,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard self.retained_operator_settings() is Some((settings, _, _)) &&
      settings.effect_http_installation is Some(effects) &&
      settings.principal == policy.principal &&
      settings.connection == policy.connection &&
      policy.current_in_original_read(self, None, false) else {
      return Err(CustodyLost)
    }
    let effect = match selection {
      OperatorProfilePath(path) => {
        guard select_local_operator_http_effect_profile(
            effects,
            settings.installation_files,
            host.session.source_path,
            path,
          )
          is Some(value) else {
          return Err(CustodyLost)
        }
        value
      }
      AdoptedRegisteredProfile(profile, _, _, _) => {
        let documents = profile.documents
        guard physical_equal(
            documents.settings_original,
            host.session.settings.original,
          ) &&
          effects.any(effect => physical_equal(effect, documents.selected)) else {
          return Err(CustodyLost)
        }
        documents.selected
      }
    }
    guard local_http_effect_files_selected(settings.installation_files, effect) else {
      return Err(CustodyLost)
    }
    guard operations.reads.http_effect_original_funding() is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    let originals = match
      select_local_operator_http_effect_originals(
        effect,
        host.session.settings,
        host.session.source_path,
        host.session.source_body,
        fund,
        issuer_subject=Some((settings.principal, settings.connection)),
        retained_linked=host.session.linked_effect_sources
          .iter()
          .find_first(linked => linked.matches(effect)),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let { profile, site, publication, custody, } = originals
    let missing_target_read = if selection
      is AdoptedRegisteredProfile(registered, approval, row, ordinal) {
      let checked = match custody {
        LinkedSourceEffect(linked) => {
          guard registered.requests is BoundLinkedRequests(requests) &&
            requests.matches(linked, row, ordinal) else {
            return Err(CustodyLost)
          }
          Ok(None)
        }
        ObjectStorageEffect(original) =>
          validate_registered_object_storage_profile(
            original,
            registered.saved_member,
            row,
          ).map(_ => None)
        ProfileDocuments =>
          validate_registered_effect_profile(
            registered.saved_member,
            approval.materials.prepared,
            row,
            profile,
            site,
            publication,
            host.session.source_body,
            settings.principal,
            fund,
          )
      }
      match checked {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    } else {
      None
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
      profile: (profile.body, profile.content_cid),
      site: (site.body, site.content_cid),
      publication: (publication.body, publication.content_cid),
      issuer: effect.issuer,
      missing_target_read,
      custody,
    })
  })
}

///|
fn validate_registered_object_storage_profile(
  original : @gcs.GcsInstalledEffectOriginal,
  saved_member : NativeRegisteredEffectRecoveryMember,
  row : NativeRegisteredEffectHttpRow,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard saved_member.kind == "delete" &&
    row.registration == "gcs" &&
    row.resource == "objects" &&
    row.connection == original.connection &&
    row.authority == original.authority &&
    row.operation.secret_path == original.secret_path &&
    row.operation.resource_origin == original.resource_origin &&
    row.operation.operation == "gcs:object:delete" &&
    row.request.operation == row.operation.operation &&
    row.request.verb == "DELETE" &&
    row.request.body.is_empty() &&
    original.members
    .iter()
    .any(mapping => {
      mapping.kind is DeleteObject &&
      mapping.target == saved_member.target &&
      mapping.mapping_ref == saved_member.mapping &&
      mapping.mapping_cid == saved_member.mapping_cid
    }) else {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
fn validate_registered_effect_profile(
  saved_member : NativeRegisteredEffectRecoveryMember,
  prepared : @host.PreparedClientEffectComputation,
  row : NativeRegisteredEffectHttpRow,
  profile : NativeLocalSelectedFile,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  account : Bytes,
  principal : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[@catalog.RegisteredMissingTargetRead?, NativeLocalAdoptionIssue] {
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let environment = @checked.effect_program_static_environment(candidate)
  local_operator_http_effect_cursor(profile.body, fund).bind(profile_cursor => {
    local_operator_http_effect_cursor(site.body, fund).bind(site_cursor => {
      match local_operator_http_effect_registration(profile_cursor) {
        Some("github") => {
          guard saved_member.kind == "create" &&
            row.registration == "github" &&
            @github.read_installed_site(
              site_cursor,
              origin => {
                @credential.valid_origin(origin) && !origin.contains("\\")
              },
              path => path.has_prefix("/"),
            )
            is Ok(identity) &&
            identity.authority == row.authority &&
            identity.connection == row.connection &&
            identity.origin == row.operation.resource_origin &&
            @github.read_installed_comment_profile(profile_cursor, account)
            is Some(original) else {
            return Err(CustodyLost)
          }
          let count = @environment.member_count(environment, MappingContracts)
          let working = operator_metadata_price(
            operator_metadata_units(
              8L * count.to_int64(),
              24L * count.to_int64(),
              0L,
              0L,
            ),
          ) catch {
            _ => return Err(ConfigurationLimit)
          }
          let text = local_account_file_read_construction(
              profile.body.length().to_int64(),
              false,
            ).execution
          guard local_account_construction_cost(text) is Some(bytes) &&
            fund(0L, working + bytes) else {
            return Err(ConfigurationLimit)
          }
          for index in 0..<count {
            guard @environment.member_at(environment, MappingContracts, index)
              is Some(mapping) else {
              continue
            }
            let body = @environment.member_body(mapping)
            guard @decode.lookup_original_field(body, "mapping_contract_cid").bind(value => {
                  @decode.text(value).to_option()
                },
              ) ==
              Some(saved_member.mapping_cid) else {
              continue
            }
            if original.owns_create_mapping(row.resource, body) {
              return Ok(None)
            }
            return Err(CustodyLost)
          }
          Err(CustodyLost)
        }
        Some("salesforce") => {
          guard row.registration == "salesforce" &&
            @salesforce_host.decode_salesforce_effect_site(
              site_cursor, principal,
            )
            is Some((site, authority, _)) &&
            authority == row.authority &&
            row.connection == "salesforce:" + site.org_id &&
            row.operation.resource_origin == site.resource_origin else {
            return Err(CustodyLost)
          }
          local_operator_http_effect_cursor(publication.body, fund).bind(publication_cursor => {
            restore_operator_salesforce_effect_publication(
              site, profile_cursor, publication_cursor, prepared, fund,
            ).map(_ => {
              @catalog.registered_missing_target_read(
                row.operation.operation,
                row.operation.path,
              )
            })
          })
        }
        _ => Err(CustodyLost)
      }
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
      policy,
      run_id,
      profile_path~,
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
    guard operations.reads.http_effect_original_funding() is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    local_operator_http_effect_cursor(original.site.0, fund).bind(site_cursor => {
      guard @salesforce_host.decode_salesforce_effect_site(
          site_cursor,
          policy.principal,
        )
        is Some((site, _, _)) else {
        return Err(CustodyLost)
      }
      local_operator_http_effect_cursor(original.profile.0, fund).bind(profile => {
        local_operator_http_effect_cursor(original.publication.0, fund).bind(publication => {
          restore_operator_salesforce_effect_publication(
            site,
            profile,
            publication,
            materials.prepared,
            fund,
          ).bind(restored => {
            guard policy.current_in_original_read(
              self,
              Some(run.request),
              false,
            ) else {
              return Err(CustodyLost)
            }
            Ok(restored)
          })
        })
      })
    })
  })
}

///|
fn restore_operator_salesforce_effect_publication(
  site : @salesforce_host.InstalledSalesforceSite,
  profile : @decode.Cursor,
  publication : @decode.Cursor,
  prepared : @host.PreparedClientEffectComputation,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @salesforce_host.SalesforceEffectPublication,
  NativeLocalAdoptionIssue,
] {
  let restored = @salesforce_host.restore_salesforce_effect_publication(
    site,
    profile,
    publication,
    @host.prepared_client_effect_computation_environment_cid(prepared),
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
  if operator_salesforce_publication_matches_program(restored, prepared) {
    Ok(restored)
  } else {
    Err(CustodyLost)
  }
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
    connection: binding.connector_registration,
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
      Ok({ operation: http.operation, verb: http.verb, path: http.path, body, })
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
    _ => exchange,
    unsent,
    installation=ExactOperatorPath(profile_path),
  )
}

///|
priv struct NativeRegisteredMutationOriginal {
  installation : NativeLocalAdoptedHttpsEffectDocuments
  connector_id : String
  binding_units : Int64
  publication_cid : String?
  site : NativeRegisteredCreateSite
  authentication : @connector_io.RestAuth
  command_permissions : Array[String]?
  codec : @installed_effect.InstalledEffectMutationCodec
  selection : @installed_effect.InstalledEffectMappingSelection
}

///|
fn NativeRegisteredMutationOriginal::approved_binding(
  self : Self,
) -> @installed_effect.InstalledEffectMutationBinding {
  {
    connector_id: self.connector_id,
    origin: self.site.origin,
    selection: self.selection,
  }
}

///|
pub struct NativeRegisteredEffectPlan {
  priv members : FixedArray[NativeRegisteredMemberPlan]
}

///|
priv enum NativeRegisteredMemberPlan {
  Create(NativeRegisteredCreatePlan)
  Mutation(NativeRegisteredMutationPlan)
  Store(NativeLocalProjectFileStorePlan)
}

///|
fn NativeRegisteredEffectPlan::demands(
  self : Self,
) -> FixedArray[@local.ClientInstalledEffectOperationDemand] {
  self.members.map(selected_member => {
    match selected_member {
      Create(plan) => plan.demand
      Mutation(plan) => plan.demand
      Store(plan) => plan.demand
    }
  })
}

///|
pub fn NativeRegisteredEffectPlan::uses_http(self : Self) -> Bool {
  self.members.any(member_plan => !(member_plan is Store(_)))
}

///|
priv struct NativeRegisteredEffectDescriptor {
  stage : Int32
  id : String
  kind : String
  target : String
  mapping_ref : String
  mapping_cid : String
}

///|
/// Select every checked occurrence before opening any target. A partial match
/// cannot lend another member's operation, even for the same installed Site.
pub fn NativeLocalJournalCapture::prepare_registered_effect_in_original_read(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  sizing : NativeSavedCreateTransportSizing?,
  store_principal~ : String? = None,
) -> Result[NativeRegisteredEffectPlan?, NativeLocalAdoptionIssue] {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let count = @syntax.effect_header_count(headers)
  guard @syntax.effect_header_at(headers, 0) is Some(first) else {
    return Ok(None)
  }
  let stage = @syntax.effect_header_stage(first)
  let max_work = @host.client_standard_effect_computation_limits().effects.max_work
  if count > max_work {
    return Err(ConfigurationLimit)
  }
  let n = count.to_int64()
  if self.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        // Member selections, the ordered demand and target vectors and the
        // temporary descriptor for each original declaration.
        record_headers: 4L + 4L * n,
        reference_slots: 4L + 16L * n,
        scalar_words: 4L + 2L * n,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
      retain_output=true,
    )
    is Err(issue) {
    return Err(issue)
  }
  let store_catalogs = if store_principal is Some(_) &&
    @host.prepared_client_effect_published_store_selected(prepared) {
    match (registered_store_operation.catalogs)(self) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  let members = Array(capacity=count)
  for index in 0..<count {
    guard @syntax.effect_header_at(headers, index) is Some(header) &&
      @syntax.effect_header_stage(header) == stage else {
      return Ok(None)
    }
    let id = @syntax.effect_header_id(header)
    let descriptor = match
      @host.client_effect_member_descriptor(prepared, stage, id, max_work) {
      Ok((ordinal, _, kind, target, mapping_ref, mapping_cid, _, _, _)) if ordinal ==
        index =>
        NativeRegisteredEffectDescriptor::{
          stage,
          id,
          kind,
          target,
          mapping_ref,
          mapping_cid,
        }
      Err(WorkLimit) => return Err(ConfigurationLimit)
      _ => return Err(CustodyLost)
    }
    if store_principal is Some(principal) &&
      store_catalogs is Some(catalogs) &&
      descriptor.kind == "command" {
      match
        (registered_store_operation.plan)(
          self, catalogs, prepared, descriptor, principal,
        ) {
        Ok(Some(plan)) => {
          members.push(NativeRegisteredMemberPlan::Store(plan))
          continue
        }
        Ok(None) => ()
        Err(issue) => return Err(issue)
      }
    }
    guard sizing is Some(sizing) else { return Ok(None) }
    if descriptor.kind == "create" {
      match
        self.prepare_registered_create_in_original_read(
          prepared, sizing, descriptor,
        ) {
        Ok(Some(create)) => {
          members.push(Create(create))
          continue
        }
        Ok(None) => ()
        Err(issue) => return Err(issue)
      }
    }
    match
      self.prepare_registered_mutation_in_original_read(
        prepared, sizing, descriptor,
      ) {
      Ok(Some(mutation)) => members.push(Mutation(mutation))
      Ok(None) => return Ok(None)
      Err(issue) => return Err(issue)
    }
  }
  Ok(Some({ members: FixedArray::from_array(members), }))
}

///|
pub struct NativeRegisteredMutationPlan {
  priv original : NativeRegisteredMutationOriginal
  priv extents : NativeEffectMutationExtents
  demand : @local.ClientInstalledEffectOperationDemand
  priv permissions : Array[String]
  priv effect_id : String
  priv kind : String
  priv context_cid : String
  priv environment_cid : String
}

///|
fn NativeLocalJournalCapture::prepare_registered_mutation_in_original_read(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  sizing : NativeSavedCreateTransportSizing,
  descriptor : NativeRegisteredEffectDescriptor,
) -> Result[NativeRegisteredMutationPlan?, NativeLocalAdoptionIssue] {
  let { stage, id, kind, target, mapping_ref, mapping_cid, } = descriptor
  let max_work = @host.client_standard_effect_computation_limits().effects.max_work
  self
  .select_registered_mutation_in_original_read(
    prepared, kind, target, mapping_ref, mapping_cid,
  )
  .bind(selected => {
    guard selected is Some(original) else { return Ok(None) }
    guard self.managed_root_path_in_original_read() is Ok(Some(root)) &&
      @installed_effect.installed_http_effect_site_context_cid(
        root,
        original.installation.principal,
        original.installation.registration,
      )
      is Some(context_cid) else {
      return Err(CustodyLost)
    }
    let environment_cid = @environment.cid(
      @checked.effect_program_static_environment(
        @host.prepared_client_effect_computation_candidate(prepared),
      ),
    )
    let permissions = match original.command_permissions {
      Some(permissions) => permissions
      None =>
        match
          @host.client_effect_member_mapping_policy(
            prepared, stage, id, max_work,
          ) {
          Ok(policy) => @environment.mapping_permission_names(policy)
          Err(WorkLimit) => return Err(ConfigurationLimit)
          Err(_) => return Err(CustodyLost)
        }
    }
    guard native_effect_mutation_extents(
        original.codec,
        original.binding_units,
        original.site.credential_command is Some(_),
        native_checkpoint_limits(),
        sizing,
      )
      is Some(extents) else {
      return Err(ConfigurationLimit)
    }
    extents
    .operation_demand(prepared, stage, id, original.codec)
    .map(demand => {
      Some({
        original,
        extents,
        demand,
        permissions,
        effect_id: id,
        kind,
        context_cid,
        environment_cid,
      })
    })
    .map_err(_ => ConfigurationLimit)
  })
}

///|
fn NativeLocalJournalCapture::select_registered_mutation_in_original_read(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  kind : String,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
) -> Result[NativeRegisteredMutationOriginal?, NativeLocalAdoptionIssue] {
  self
  .adopted_sdk_https_effects_in_original_read()
  .bind(documents => {
    if documents.is_empty() {
      return Ok(None)
    }
    self.with_current_adoption_material_in_original_read((host, _, operations) => {
      guard operations.reads.http_effect_original_funding() is Some(fund) else {
        return Err(ConfigurationLimit)
      }
      let environment = @checked.effect_program_static_environment(
        @host.prepared_client_effect_computation_candidate(prepared),
      )
      let mut selected = None
      for document in documents {
        guard @http_effects.select_installed_http_effect_mapping(
            document.registration,
            kind,
            target,
          )
          is Some((_, handler)) &&
          (
            handler is LinkedMutation(_) ||
            handler is PublishedMutation(_) ||
            handler is SavedMutation(_)
          ) else {
          continue
        }
        guard physical_equal(
            document.settings_original,
            host.session.settings.original,
          ) &&
          document.selected.select_originals(host.session.settings)
          is Some((profile, site, publication)) else {
          return Err(CustodyLost)
        }
        let material = match handler {
          LinkedMutation(registration) => {
            guard document.linked_source is Some(linked) &&
              host.session.linked_effect_sources.any(original => {
                physical_equal(original, linked)
              }) else {
              return Err(CustodyLost)
            }
            if !target.has_prefix("connector://" + linked.connector_id + "/") {
              continue
            }
            registered_linked_effect_material(
              document, linked, registration, environment, profile, site, publication,
              kind, target, mapping_ref, mapping_cid, fund,
            )
          }
          PublishedMutation(registration) => {
            guard operations.reads.published_effect_environment_funding()
              is Some(fund_publication) else {
              return Err(ConfigurationLimit)
            }
            registered_published_effect_material(
              self,
              document,
              registration,
              environment,
              profile,
              site,
              publication,
              host.session.source_body,
              host.session.managed_root_path(),
              kind,
              target,
              mapping_ref,
              mapping_cid,
              fund,
              fund_publication,
            )
          }
          SavedMutation(registration) =>
            registered_saved_mutation_material(
              document,
              registration,
              environment,
              profile,
              site,
              publication,
              host.session.source_body,
              target,
              mapping_ref,
              mapping_cid,
              fund,
            )
          _ => continue
        }
        match material {
          Ok(Some(value)) => {
            guard selected is None else { return Err(CustodyLost) }
            selected = Some(value)
          }
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
      }
      Ok(selected)
    })
  })
}

///|
fn registered_linked_effect_material(
  installation : NativeLocalAdoptedHttpsEffectDocuments,
  linked : NativeLocalLinkedEffectSource,
  registration : @http_effects.InstalledLinkedMutationRegistration,
  environment : @environment.WireEnvironment,
  profile_file : NativeLocalSelectedFile,
  site_file : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  kind : String,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredMutationOriginal?, NativeLocalAdoptionIssue] {
  if registration.original is Source(original) {
    return registered_source_mutation_material(
      installation, linked, original, environment, profile_file, site_file, publication,
      kind, target, mapping_ref, mapping_cid, fund,
    )
  }
  guard registration.original is Publication(registration) else {
    return Err(CustodyLost)
  }
  let prefix = "connector://" + linked.connector_id + "/"
  let resource = target.unsafe_substring(
    start=prefix.length(),
    end=target.length(),
  )
  registered_effect_original_mapping(
    environment,
    mapping_ref,
    mapping_cid,
    target,
    profile_file.body.length(),
    fund,
  ).bind(mapping => {
    local_operator_http_effect_cursor(profile_file.body, fund).bind(profile => {
      local_operator_http_effect_cursor(linked.profile, fund).bind(source => {
        guard (registration.mapping)(
            profile,
            source,
            mapping,
            linked.connector_id,
            resource,
          )
          is Some(shape) else {
          return Ok(None)
        }
        guard @decode.lookup_original_field(source, "version")
          .bind(value => @decode.text(value).to_option())
          .bind(@http_sources.installed_http_source_registration)
          is Some(registered) &&
          registered.name == linked.registration else {
          return Err(CustodyLost)
        }
        let admitted = local_operator_http_effect_cursor(site_file.body, fund).bind(site => {
            admit_local_registered_effect_site(
              registered,
              linked.connector_id,
              source,
              site,
            )
          },
        )
        admitted.bind(site => {
          guard site.site.secret is Environment(credential_environment) &&
            credential_environment ==
            linked.original_site.credential_environment &&
            site.connection == linked.original_site.connection &&
            site.site.origin == linked.original_site.origin &&
            site.site.credential.issuer == linked.original_site.authority else {
            return Err(CustodyLost)
          }
          let selection : @installed_effect.InstalledEffectMappingSelection = {
            resource,
            mapping_ref,
            mapping_cid,
          }
          guard effect_mutation_binding_units(mapping, selection, [
              shape.resource_type,
              site.site.origin,
              linked.site_scope,
              linked.connector_id,
            ])
            is Some(binding_units) else {
            return Err(ConfigurationLimit)
          }
          local_operator_http_effect_cursor(publication.body, fund)
          .bind(metadata => {
            (registration.delivery)(
              profile,
              source,
              metadata,
              site.site.origin,
              selection,
              binding_units,
              fund,
            ).map_err(local_effect_declaration_issue)
          })
          .map(codec => {
            Some({
              installation,
              connector_id: linked.connector_id,
              binding_units: binding_units.to_int64(),
              publication_cid: None,
              command_permissions: None,
              selection,
              codec,
              site: {
                origin: site.site.origin,
                connection: site.connection,
                credential: site.site.credential,
                certificate_authority_path: site.site.ca_path,
                credential_environment: Some(credential_environment),
                credential_command: None,
              },
              authentication: @connector_io.rest_bearer_auth(),
            })
          })
        })
      })
    })
  })
}

///|
fn registered_published_effect_material(
  capture : NativeLocalJournalCapture,
  installation : NativeLocalAdoptedHttpsEffectDocuments,
  registration : @http_effects.InstalledPublishedMutationRegistration,
  environment : @environment.WireEnvironment,
  profile : NativeLocalSelectedFile,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  account : Bytes,
  managed_root : String?,
  kind : String,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
  fund : (Int64, Int64) -> Bool,
  fund_publication : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredMutationOriginal?, NativeLocalAdoptionIssue] {
  adopted_published_effect_original(
    capture.published_effect_environment_in_original_read(
      fund,
      placement_funding=Some(fund_publication),
    ),
    installation,
    registration,
    profile,
    site,
    publication,
    account,
    managed_root,
    fund,
  ).bind(original => {
    guard registration.supports_kind.map_or(true, supports => {
      supports(original.input.writes, kind)
    }) else {
      return Ok(None)
    }
    let connector_id = original.input.connector_id
    let prefix = "connector://" + connector_id + "/"
    let command = kind == "command"
    let resource = if command {
      target
    } else {
      guard target.has_prefix(prefix) else { return Ok(None) }
      target.unsafe_substring(start=prefix.length(), end=target.length())
    }
    let selection : @installed_effect.InstalledEffectMappingSelection = {
      resource,
      mapping_ref,
      mapping_cid,
    }
    let scope = [connector_id, original.site.site.origin]
    for name, field in original.input.site.fields {
      if @decode.text(field) is Ok(value) {
        scope.push(value)
      }
      scope.push(name)
    }
    registered_effect_original_mapping(
      environment,
      mapping_ref,
      mapping_cid,
      target,
      profile.body.length(),
      fund,
      command~,
    ).bind(mapping => {
      if command &&
        @decode.lookup_original_field(mapping, "connector_id").bind(value => {
          @decode.text(value).to_option()
        }) !=
        Some(connector_id) {
        return Ok(None)
      }
      guard effect_mutation_binding_units(mapping, selection, scope, command~)
        is Some(binding_units) else {
        return Err(ConfigurationLimit)
      }
      let site = original.site.site
      let (credential_environment, credential_command) = match site.secret {
        Environment(name) => (Some(name), None)
        Resolver => {
          guard registration.credential_command is Some(credential_command) &&
            credential_command(original.input.site) is Some(command) else {
            return Err(CustodyLost)
          }
          (None, Some(command))
        }
        File(_) => return Err(CustodyLost)
      }
      guard installed_effect_publication_cid(publication.body, fund)
        is Some(publication_cid) else {
        return Err(ConfigurationLimit)
      }
      let command_permissions = if command {
        guard @decode.lookup_original_field(mapping, "permissions")
          is Some(fields) &&
          @decode.array_length(fields) is Some(count) else {
          return Err(CustodyLost)
        }
        guard @execution.preparation_array_representation(
            1L,
            count.to_int64(),
            false,
          ).bind(@execution.preparation_representation_cost)
          is Some(storage) &&
          fund(storage, storage) else {
          return Err(ConfigurationLimit)
        }
        let permissions = Array(capacity=count)
        for index in 0..<count {
          guard @decode.element_at(fields, index).bind(value => {
              @decode.text(value).to_option()
            })
            is Some(value) else {
            return Err(CustodyLost)
          }
          permissions.push(value)
        }
        Some(permissions)
      } else {
        None
      }
      (registration.delivery)(original.input, environment, kind, selection, {
        binding_units,
        max_saved_response_bytes: registered_effect_saved_response_limit(),
      })
      .map_err(local_effect_declaration_issue)
      .bind(codec => {
        let selected = codec.binding.selection
        guard selected.mapping_ref == mapping_ref &&
          selected.mapping_cid == mapping_cid &&
          (command || selection == selected) else {
          return Err(CustodyLost)
        }
        Ok(
          Some({
            installation,
            connector_id,
            binding_units: binding_units.to_int64(),
            publication_cid: Some(publication_cid),
            command_permissions,
            codec,
            authentication: @connector_io.rest_bearer_auth(),
            selection: selected,
            site: {
              origin: site.origin,
              connection: original.site.connection,
              credential: site.credential,
              certificate_authority_path: site.ca_path,
              credential_environment,
              credential_command,
            },
          }),
        )
      })
    })
  })
}

///|
/// Hash the adopted publication body while it is borrowed. A retained
/// Published Catalog may be larger than the signed recovery envelope.
fn installed_effect_publication_cid(
  wire : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> String? {
  guard @encode.hash_writer_construction_inventory(0, 0) is Some(hash) &&
    @execution.preparation_representation_cost({
      record_headers: hash.record_headers + 1L,
      reference_slots: hash.reference_slots,
      scalar_words: hash.scalar_words,
      owned_utf16_units: hash.owned_utf16_units + 71L,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(working) &&
    @execution.preparation_representation_cost(
      operator_metadata_units(1L, 0L, 0L, 71L),
    )
    is Some(retained) &&
    fund(retained, working) else {
    return None
  }
  Some("sha256:" + @sha.hex(wire))
}

///|
/// Reproduce the Site binding before consuming a saved request. The runtime,
/// signed configuration files and checked Environment supply the preimage.
fn NativeRegisteredMutationOriginal::recovery_binding(
  self : Self,
  context_cid : String,
  runtime_cid : String,
  environment_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> (Json, String)? {
  let installed = self.installation
  let limits = native_checkpoint_limits()
  let units = installed.site.length().to_int64() +
    (if self.publication_cid is None {
      installed.publication.length().to_int64()
    } else {
      0L
    })
  guard units <= limits.max_wire_bytes.to_int64() &&
    @local.installed_effect_normalized_dependency_capacity(
      units.to_int(),
      Int32::min(units.to_int(), limits.max_nodes),
      limits.max_depth,
    )
    is Some(capacity) &&
    fund(capacity.retained_bytes, capacity.execution_bytes) else {
    return None
  }
  let (site, metadata_cid) = (
    native_local_effect_preview_json(@utf8.decode(installed.site)),
    match self.publication_cid {
      Some(cid) => Some(cid)
      None =>
        @installed_effect.installed_http_effect_value_cid(
          native_local_effect_preview_json(@utf8.decode(installed.publication)),
        )
    },
  ) catch {
    _ => return None
  }
  let recovery = self.codec.recovery
  guard metadata_cid is Some(metadata_cid) &&
    @installed_effect.installed_http_effect_value_cid({
      "version": Json(recovery.site_binding_version),
      "contextCid": Json(context_cid),
      "runtimeBundleCid": Json(runtime_cid),
      "metadataCid": Json(metadata_cid),
      "site": site,
    })
    is Some(binding_cid) &&
    @installed_effect.installed_http_effect_value_cid({
      "version": Json(recovery.generation_version),
      "siteBindingCid": Json(binding_cid),
      "environmentCid": Json(environment_cid),
      "writes": Json::array(recovery.writes),
    })
    is Some(generation_cid) &&
    !recovery.binding_fields.contains("siteBindingCid") &&
    !recovery.binding_fields.contains("generationCid") else {
    return None
  }
  let fields = recovery.binding_fields.copy()
  fields["siteBindingCid"] = Json(binding_cid)
  fields["generationCid"] = Json(generation_cid)
  Some((Json::object(fields), binding_cid))
}

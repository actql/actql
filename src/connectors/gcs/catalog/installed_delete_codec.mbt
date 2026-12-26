///|
pub fn admit_gcs_installed_delete_codec(
  profile : @decode.ObjectView,
  publication : Bytes,
  installation_cid : String,
  target : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  admit_gcs_installed_delete_original(
    profile, publication, installation_cid, target, selection, fund,
  ).bind(GcsInstalledDeleteOriginal::mutation_codec)
}

///|
pub fn GcsInstalledDeleteOriginal::mutation_codec(
  self : Self,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let binding = self.binding
  let limits = binding.limits
  let metadata = limits.metadata
  let operation = "gcs:object:delete"
  let connector_id = self.connector_id
  let selection = self.selection
  let resource = selection.resource
  guard @installed_effect.installed_opaque_row_effect_footprint(
      "gcs",
      resource,
      "file",
      binding.catalog_cid,
      "name",
    )
    is Some(footprint) else {
    return Err(InvalidConfiguration)
  }
  let quote = (phase, bytes) => {
    object_delete_construction_capacity(
      phase,
      bytes,
      metadata.max_nodes,
      metadata.max_depth,
      metadata.max_metadata_entries,
      limits.max_path_bytes,
      gcs_delete_recovery_bytes,
    )
  }
  guard quote("request", 0) is Some(request) &&
    quote("target", metadata.max_bytes) is Some(target) &&
    quote("restore", metadata.max_bytes) is Some(restore) &&
    quote("reply", 0) is Some(response) else {
    return Err(ConfigurationCapacity)
  }
  let read : @installed_effect.InstalledEffectMutationReadRecipe = {
    operation: "gcs:file:read",
    max_request_bytes: 0,
    max_response_bytes: metadata.max_bytes,
    checks_target: true,
    capacity: target,
  }
  let scope = binding.installation_cid
  let identify = (value, selector) => {
    guard value == "" &&
      @scalar.admit_utf8_length(selector, limits.max_path_bytes) is Ok(_) &&
      metadata_cursor(@utf8.encode(selector), {
        ..metadata,
        max_bytes: limits.max_path_bytes,
      })
      is Ok(cursor) &&
      @decode.text(cursor) is Ok(name) &&
      mutation_json(
        {
          "operation": Json(operation),
          "catalogCid": Json(binding.catalog_cid),
          "mappingCid": Json(binding.contract_cid),
          "name": Json(name),
        },
        limits.max_identity_bytes,
        metadata,
      )
      is Ok(wire) else {
      return None
    }
    Some((name, collection_cid(wire)))
  }
  Ok({
    revision: "gcs/0.1",
    site_scope: scope,
    describe: [],
    target_read_recipes: [read],
    recovery: {
      kind: "gcs-registered-delete",
      site_binding_version: "actql-installed-gcs-effect-binding/0.1",
      generation_version: "actql-installed-gcs-effect-generation/0.1",
      envelope_version: "actql-installed-gcs-delete-recovery/0.1",
      binding_fields: {
        "connectorId": Json(connector_id),
        "origin": Json(gcs_source_origin),
        "installationCid": Json(scope),
        "catalogCid": Json(binding.catalog_cid),
      },
      writes: [
        {
          "resource": Json(resource),
          "mappingRef": Json(selection.mapping_ref),
          "mappingCid": Json(selection.mapping_cid),
        },
      ],
    },
    candidate: (value, selector, fund) => {
      guard fund(request.retained_bytes, request.execution_bytes) else {
        return Err(ConfigurationCapacity)
      }
      guard identify(value, selector) is Some((name, logical_cid)) &&
        self.target_request(name) is Ok(target_request) else {
        return Err(InvalidConfiguration)
      }
      let check : @installed_effect.InstalledEffectMutationRead = {
        resource,
        checks_target: true,
        request: target_request,
        capacity: target,
        project: receipt => {
          self
          .observe_target(name, receipt.response)
          .to_option()
          .map(observed => {
            @installed_effect.Before(
              observed.before_wire,
              observed.version_cid,
              Some(observed.recovery_wire),
            )
          })
        },
      }
      Ok({ logical_cid, footprint, checks: [check], })
    },
    prepare: (row, fund) => {
      guard row.connector_id == connector_id &&
        row.site_scope == scope &&
        row.origin == gcs_source_origin &&
        row.resource == resource &&
        row.mapping_ref == selection.mapping_ref &&
        row.mapping_cid == selection.mapping_cid &&
        mutation_cid(row.dispatch_key_cid) &&
        row.target_recovery_wire is Some(original) else {
        return Err(InvalidConfiguration)
      }
      guard fund(restore.retained_bytes, restore.execution_bytes) else {
        return Err(ConfigurationCapacity)
      }
      guard identify(row.value_wire, row.selector_wire)
        is Some((name, logical_cid)) &&
        self.restore_target(name, original) is Ok(write) else {
        return Err(InvalidConfiguration)
      }
      let recovery_wire = row.dispatch_key_cid +
        "/" +
        write.cid +
        "/" +
        write.original.response_sha256
      guard row.saved_request_wire is None ||
        row.saved_request_wire == Some(recovery_wire) else {
        return Err(InvalidConfiguration)
      }
      Ok({
        original: { logical_cid, request_cid: write.cid, body: write.body, },
        recovery_wire,
        request: {
          operation,
          verb: Delete,
          path: write.path,
          headers: [],
          response_headers: [],
          body: b"",
          max_request_bytes: 0,
          max_response_bytes: metadata.max_bytes,
        },
        project: (_, reply) => {
          match
            classify_object_mutation_response(
              binding,
              write,
              reply.status,
              reply.body,
            ) {
            Ok(Applied) if reply.accepted =>
              Some({ "state": "applied", "result": {} })
            Ok(Conflict) =>
              Some({
                "state": "failed",
                "error": {
                  "code": "conflict",
                  "message": "The original GCS mutation precondition failed",
                },
              })
            _ => None
          }
        },
      })
    },
    recipe: {
      operation,
      max_rows: 200,
      max_recovery_bytes: 1048576,
      row_input: {
        max_input_bytes: limits.max_path_bytes,
        max_nodes: metadata.max_nodes,
        max_depth: metadata.max_depth,
      },
      request,
      finalization: restore,
      target,
      writes: [
        {
          operation,
          verb: Delete,
          max_request_bytes: 0,
          max_response_bytes: metadata.max_bytes,
          response,
        },
      ],
    },
  })
}

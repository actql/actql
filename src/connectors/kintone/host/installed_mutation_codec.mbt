///|
pub fn KintoneInstalledMutationOriginal::mutation_codec(
  self : Self,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let profile = self.profile
  let selection = self.selection
  let limits = self.limits()
  let (family, primary, operation, routes) = match self.mapping {
    Delete(_) => ("delete", "$id", "kintone:records:delete", [DeleteRecord])
    Update(_) => ("update", "$id", "kintone:records:update", [UpdateRecord])
    Upsert(mapping) =>
      (
        "key-upsert",
        record_key_upsert_mapping_key(mapping),
        "kintone:records:upsert",
        [UpdateRecord, CreateRecord],
      )
  }
  let hash = @installed_effect.installed_http_effect_value_cid
  guard self.mutation_capacity(limits) is Some(capacity) &&
    self.form_request() is Some(form) &&
    hash({ "origin": Json(self.origin), "appId": Json(profile.app_id) })
    is Some(boundary) &&
    @installed_effect.installed_opaque_row_effect_footprint(
      "kintone",
      selection.resource,
      "relation",
      boundary,
      primary,
    )
    is Some(footprint) else {
    return Err(ConfigurationCapacity)
  }
  let form_read : @installed_effect.InstalledEffectMutationRead = {
    resource: self.form_resource,
    checks_target: false,
    request: form,
    capacity: capacity.form,
    project: receipt => {
      if self.verify_form(receipt.response) {
        Some(Verified)
      } else {
        None
      }
    },
  }
  let form_recipe = form_read.recipe()
  let target_recipe : @installed_effect.InstalledEffectMutationReadRecipe = {
    operation: "kintone:records:target-read",
    max_request_bytes: profile.max_request_bytes,
    max_response_bytes: profile.form.max_bytes,
    checks_target: true,
    capacity: capacity.target,
  }
  let writes : Array[@installed_effect.InstalledEffectMutationWriteRecipe] = routes.map(route => {
      let target = kintone_http_target(route, self.guest_space)
      {
        operation: target.operation,
        verb: target.verb,
        max_request_bytes: profile.max_request_bytes,
        max_response_bytes: profile.form.max_bytes,
        response: capacity.response,
      }
    },
  )
  let propose = (value, selector) => {
    guard @scalar.admit_utf8_length(selector, profile.max_request_bytes)
      is Ok(_) else {
      return None
    }
    let parsed = @json.parse(selector) catch { _ => return None }
    guard parsed is String(identity) else { return None }
    guard self.propose(identity, value, limits) is Some((proposal, request)) &&
      @sha.text_hex(value) is Ok(value_hash) &&
      hash({
        "operation": Json(operation),
        "mappingCid": Json(selection.mapping_cid),
        "appId": Json(profile.app_id),
        "path": Json(request.path),
        "targetQuerySha256": Json(@sha.hex(request.body)),
        "valueSha256": Json(value_hash),
      })
      is Some(logical_cid) else {
      return None
    }
    Some((logical_cid, proposal, request))
  }
  Ok({
    revision: "kintone/0.1",
    site_scope: profile.app_id,
    describe: [],
    target_read_recipes: [form_recipe, target_recipe, form_recipe],
    recovery: {
      kind: "kintone-" + family + "-requests",
      site_binding_version: "actql-installed-kintone-binding/0.1",
      generation_version: "actql-installed-kintone-effect-generation/0.1",
      envelope_version: "actql-installed-kintone-" + family + "-recovery/0.1",
      binding_fields: {
        "connectorId": Json(profile.connector_id),
        "origin": Json(self.origin),
        "appId": Json(profile.app_id),
        "guestSpaceId": self.guest_space
        .map(Json::string)
        .unwrap_or(Json::null()),
      },
      writes: [
        {
          "resource": Json(selection.resource),
          "mappingRef": Json(selection.mapping_ref),
          "mappingCid": Json(selection.mapping_cid),
        },
      ],
    },
    candidate: (value, selector, fund) => {
      guard fund(
        capacity.request.retained_bytes,
        capacity.request.execution_bytes,
      ) else {
        return Err(ConfigurationCapacity)
      }
      guard propose(value, selector) is Some((logical_cid, proposal, request)) else {
        return Err(InvalidConfiguration)
      }
      let target : @installed_effect.InstalledEffectMutationRead = {
        resource: selection.resource,
        checks_target: true,
        request,
        capacity: capacity.target,
        project: receipt => {
          guard self.observe_target(proposal, receipt.response, limits)
            is Some(target) else {
            return None
          }
          match (target.before_wire, target.version_cid) {
            (Some(before), Some(version)) =>
              Some(Before(before, version, Some(target.recovery_wire)))
            (None, None) if family == "key-upsert" =>
              Some(Absent(Some(target.recovery_wire)))
            _ => None
          }
        },
      }
      Ok({ logical_cid, footprint, checks: [form_read, target, form_read], })
    },
    prepare: (row, fund) => {
      guard row.connector_id == profile.connector_id &&
        row.site_scope == profile.app_id &&
        row.origin == self.origin &&
        row.resource == selection.resource &&
        row.mapping_ref == selection.mapping_ref &&
        row.mapping_cid == selection.mapping_cid &&
        @publication.valid_contract_cid(row.dispatch_key_cid) &&
        row.target_recovery_wire is Some(observed) else {
        return Err(InvalidConfiguration)
      }
      guard fund(
        capacity.restore.retained_bytes,
        capacity.restore.execution_bytes,
      ) else {
        return Err(ConfigurationCapacity)
      }
      guard propose(row.value_wire, row.selector_wire)
        is Some((logical_cid, proposal, _)) &&
        self.restore_target(proposal, observed, limits) is Some(write) &&
        self.write_request(write) is Some(request) &&
        @sha.text_hex(observed) is Ok(observation_hash) &&
        hash({
          "dispatchKeyCid": Json(row.dispatch_key_cid),
          "logicalCid": Json(logical_cid),
          "targetSha256": Json(observation_hash),
          "operation": Json(request.operation),
          "method": Json(request.verb.name()),
          "path": Json(request.path),
          "bodySha256": Json(@sha.hex(request.body)),
        })
        is Some(request_cid) else {
        return Err(InvalidConfiguration)
      }
      let recovery_wire = row.dispatch_key_cid + "/" + request_cid
      guard row.saved_request_wire is None ||
        row.saved_request_wire == Some(recovery_wire) else {
        return Err(InvalidConfiguration)
      }
      let body = @utf8.decode(request.body) catch {
        _ => return Err(InvalidConfiguration)
      }
      Ok({
        original: { logical_cid, request_cid, body, },
        recovery_wire,
        request,
        project: (_, reply) => write.project(reply, limits.response),
      })
    },
    recipe: {
      operation,
      max_rows: 200,
      max_recovery_bytes: kintone_mutation_recovery_bytes,
      row_input: {
        max_input_bytes: profile.max_request_bytes,
        max_nodes: profile.values.max_nodes,
        max_depth: profile.values.max_depth,
      },
      request: capacity.request,
      finalization: capacity.restore,
      target: capacity.target,
      writes: FixedArray::from_array(writes),
    },
  })
}

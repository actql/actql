///|
pub(all) struct NativeRegisteredMutationSubmission {
  plan : NativeRegisteredMutationPlan
  runtime : NativeLocalPackagedRuntime
  transport : NativeRegisteredCreateTransport[Unit]
  close_key : NativeLocalHttpSourceCleanup
  diagnostic_ceiling : Int32
}

///|
priv struct NativeRegisteredMutationRow {
  selector : String
  value : String
  proposal : String
  logical_cid : String
  checks : FixedArray[@installed_effect.InstalledEffectMutationRead]
  mut target_recovery_wire : String?
}

///|
priv struct NativeRegisteredMutationCapture {
  plan : NativeRegisteredMutationPlan
  binding : Json
  binding_cid : String
  runtime_cid : String
  projection : NativeRegisteredMutationProjection
}

///|
/// The member binding still owns its declared metadata checks if a selector
/// or value was rejected. No partial rows can be observed or sealed.
priv enum NativeRegisteredMutationProjection {
  RefusedInput(NativeLocalFileEffectTargetIssue)
  AdmittedRows(String, Json, Array[NativeRegisteredMutationRow])
}

///|
pub async fn NativeRegisteredMutationSubmission::return_observation(
  self : Self,
) -> Bool noraise {
  let returned = (self.transport.return_transport)()
  let key = self.close_key.close()
  returned && key
}

///|
fn NativeRegisteredMutationPlan::capture_rows(
  self : Self,
  runtime_cid : String,
  wires : Array[(String, String)],
  construction : NativeLocalEffectCaptureConstruction,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> NativeRegisteredMutationCapture raise NativeLocalEffectPreviewIssue {
  let codec = self.original.codec
  let installed = self.original.installation
  let limits = native_checkpoint_limits()
  guard wires.length() > 0 && wires.length() <= codec.recipe.max_rows else {
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  guard self.original.recovery_binding(
      self.context_cid,
      runtime_cid,
      self.environment_cid,
      (held, peak) => {
        construction.prepare_body(
          report,
          @execution.execution_capacity(held, peak),
        )
      },
    )
    is Some((binding, binding_cid)) else {
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  let capture = projection => NativeRegisteredMutationCapture::{
    plan: self,
    binding,
    binding_cid,
    runtime_cid,
    projection,
  }
  let rows = Array(capacity=wires.length())
  let logical : Array[Json] = Array(capacity=wires.length())
  let footprints = Array(capacity=wires.length())
  // CREATE has no selector. The shared inventory assigns an occurrence to
  // each After value and orders the candidate, Preview and recovery together.
  let (inventory, initial) = if self.kind == "create" {
    let (ordered, held) = construction.fund_create_row_inventory(
      wires, limits, 0L, report,
    )
    (Some(ordered), held)
  } else {
    (None, 0L)
  }
  let mut retained = initial
  let mut remaining = limits.max_wire_bytes
  for index in 0..<wires.length() {
    let (selector, proposal) = match inventory {
      Some(ordered) => {
        let (source, identity) = ordered[index]
        (identity, wires[source].1)
      }
      None => wires[index]
    }
    guard @scalar.admit_utf8_length(
        selector,
        codec.recipe.row_input.max_input_bytes,
      )
      is Ok(selector_bytes) &&
      @scalar.admit_utf8_length(proposal, remaining - selector_bytes)
      is Ok(proposal_bytes) else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    remaining -= selector_bytes + proposal_bytes
    retained = construction.fund_preview_target_row(proposal, retained, report)
    let parsed = native_local_effect_preview_json(proposal)
    guard parsed is Object(fields) else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    let value = match fields.get("value") {
      None if self.kind == "delete" &&
        fields.get("state") == Some(Json("not_applicable")) => ""
      Some(value) if self.kind != "delete" => {
        guard saved_registered_create_outcome(value, limits) is Some(wire) else {
          raise NativeLocalEffectPreviewIssue::TargetUnavailable
        }
        wire
      }
      _ => raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    guard @scalar.admit_utf8_length(
        value,
        codec.recipe.row_input.max_input_bytes,
      )
      is Ok(_) &&
      construction.prepare_body(
        report,
        Some(
          @local.installed_effect_operation_extent_capacity(
            self.extents.logical_request,
          ),
        ),
      ) else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    let candidate = match
      codec.prepare_candidate(value, selector, (held, peak) => {
        construction.prepare_body(
          report,
          @execution.execution_capacity(held, peak),
        )
      }) {
      Ok(candidate) => candidate
      Err(InvalidConfiguration) => return capture(RefusedInput(RejectedTarget))
      Err(RefusedWriteValue(field~, kind~, expected_type~)) =>
        return capture(
          RefusedInput(
            native_local_effect_write_value_refusal(field, kind, expected_type),
          ),
        )
      Err(ConfigurationCapacity) =>
        raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    let observation_bytes = codec.recipe.target.retained_bytes
    guard construction.prepare_body(
      report,
      @execution.execution_capacity(observation_bytes, observation_bytes),
    ) else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    rows.push({
      selector,
      value,
      proposal,
      logical_cid: candidate.logical_cid,
      checks: candidate.checks,
      target_recovery_wire: None,
    })
    logical.push(Json(candidate.logical_cid))
    footprints.push(candidate.footprint)
  }
  let original = self.original
  let capability = @installed_effect.installed_row_effect_capability_value(
    installed.registration,
    codec.revision,
    runtime_cid,
    binding_cid,
    original.site.connection,
    original.selection.resource,
    original.selection.mapping_cid,
    codec.recipe.operation,
    logical,
  )
  guard @installed_effect.installed_http_effect_value_cid(capability)
    is Some(capability) &&
    installed_mutation_member_footprint(footprints) is Some(footprint) else {
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  capture(AdmittedRows(capability, footprint, rows))
}

///|
fn NativeRegisteredMutationCapture::seal_recovery(
  self : Self,
  member_index : Int32,
  keys : FixedArray[@effect.EffectDispatchKey],
  fund : (Int64, Int64) -> Bool,
) -> @host.EffectConnectorRecovery raise NativeLocalFileEffectTargetIssue {
  guard self.projection is AdmittedRows(_, _, rows) &&
    rows.length() == keys.length() else {
    raise RequestUnavailable
  }
  let original = self.plan.original
  let limits = native_checkpoint_limits()
  let binding = original.approved_binding()
  let requests = Array(capacity=keys.length())
  let recovery_bytes = Int32::min(
    limits.max_wire_bytes,
    original.codec.recipe.max_recovery_bytes,
  )
  let mut remaining = recovery_bytes
  for index, row in rows {
    let approved : @installed_effect.InstalledEffectApprovedRow = {
      value_wire: row.value,
      selector_wire: row.selector,
      dispatch_key_cid: @effect.effect_dispatch_key_cid(keys[index]),
      target_recovery_wire: row.target_recovery_wire,
      saved_request_wire: None,
    }
    guard original.codec.prepare_delivery(binding, approved, fund)
      is Ok(delivery) &&
      delivery.original.logical_cid == row.logical_cid &&
      @scalar.admit_utf8_length(delivery.recovery_wire, remaining) is Ok(bytes) else {
      raise RequestUnavailable
    }
    remaining -= bytes
    if row.target_recovery_wire is Some(wire) {
      guard @scalar.admit_utf8_length(wire, remaining) is Ok(bytes) else {
        raise RequestUnavailable
      }
      remaining -= bytes
    }
    requests.push(
      installed_mutation_recovery_row_wire(
        delivery.recovery_wire,
        row.target_recovery_wire,
      ),
    )
  }
  let descriptor : Json = {
    "effectId": Json(self.plan.effect_id),
    "memberIndex": Json::number(member_index.to_double()),
    "kind": Json(self.plan.kind),
    "resource": Json(original.selection.resource),
    "mappingRef": Json(original.selection.mapping_ref),
    "mappingCid": Json(original.selection.mapping_cid),
  }
  let envelope : Json = {
    "version": Json(original.codec.recovery.envelope_version),
    "binding": self.binding,
    "member": descriptor,
    "requests": Json::array(requests),
  }
  guard saved_registered_create_outcome(envelope, limits) is Some(wire) &&
    @scalar.admit_utf8_length(wire, recovery_bytes) is Ok(_) &&
    @sha.text_hex(wire) is Ok(hash) else {
    raise RequestUnavailable
  }
  {
    kind: original.codec.recovery.kind,
    observation_cid: "sha256:" + hash,
    wire,
  }
}

///|
async fn NativeRegisteredMutationSubmission::observe_target(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  input : NativeLocalRegisteredEffectTargetInput,
  capture : NativeRegisteredMutationCapture,
  primitives : @filesystem.LocalRootPrimitives?,
) -> NativeLocalRegisteredEffectPreviewTarget raise NativeLocalFileEffectTargetIssue {
  let original = self.plan.original
  guard policy.principal == original.installation.principal else {
    raise RejectedTarget
  }
  let site = original.site.credential
  let journal = operation.receiver.capture
  let (issuer, physical) = operation.with_create_preparation_read(() => {
    self.close_key
    .bind_read_key(
      journal,
      site,
      Installed(None),
      policy.crypto,
      self.diagnostic_ceiling,
      primitives?,
    )
    .map_err(_ => ObservationUnavailable)
    .bind(issuer => {
      (self.transport.lend)(
        native_registered_create_http(
          original.site,
          policy.principal,
          original.installation.registration,
          self.plan.extents.max_http_response_bytes,
          authentication=original.authentication,
        ),
      )
      .map(physical => (issuer, physical))
      .map_err(_ => ObservationUnavailable)
    })
  })
  let invocation = @publication.publication_contract_identity(input.invocation)
  async fn observe(
    check : @installed_effect.InstalledEffectMutationRead,
    row : Bool,
    slot : Int32,
    ordinal : Int32,
    logical : String,
  ) -> @installed_effect.InstalledEffectTargetObservation raise NativeLocalFileEffectTargetIssue {
    let request = check.request
    let current = () => {
      operation.registered_effect_read_current(
        policy,
        input,
        check.resource,
        original.site.connection,
      )
    }
    guard current() &&
      (check.role != TargetOrNotFound || (row && self.plan.kind == "upsert")) &&
      portable_saved_effect_http_request(original.site.origin, request)
      is Ok((_, declared)) &&
      @connector_io.credential_request_target(request.path) is Some(target) else {
      raise RejectedTarget
    }
    let dispatch = http_source_binding_cid([
      "actql-effect-preparation-target/0.1",
      invocation,
      original.selection.mapping_cid,
      row.to_string(),
      slot.to_string(),
      ordinal.to_string(),
      logical,
    ])
    let (base, staged) = self.plan.extents.preparation_read(
      check.role,
      check.input,
    )
    let check = { ..check, input: staged, }
    let projected = operation.observe_registered_effect_preparation_http(
      input,
      issuer,
      declared,
      {
        principal: policy.principal,
        namespace_id: site.namespace_id,
        environment: site.environment,
        site_key: site.site_key,
        site_generation: site.site_generation,
        runtime_bundle_cid: capture.runtime_cid,
        connector_registration: original.installation.registration,
        connector_revision: original.codec.revision,
        resource_origin: original.site.origin,
        operation: request.operation,
        run_invocation_cid: invocation,
        task_attempt: 1,
        dispatch_request_cid: dispatch,
      },
      target,
      request,
      physical,
      self.transport.return_transport,
      current,
      (body, receipt, receive_returned) => {
        match
          fund_mutation_read_input(
            body,
            check,
            base,
            receipt.response.body,
            receive_returned,
          ) {
          Ok(_) =>
            match project_registered_mutation_read(check, receipt) {
              Some(Absent(_) as absent) if receipt.response.status == 404 &&
                check.role == TargetOrNotFound => Some(Ok(absent))
              Some(value) if receipt.response.status != 404 => Some(Ok(value))
              _ => None
            }
          Err(issue) => Some(Err(issue))
        }
      },
      per_row=row,
      slot~,
      ordinal~,
      allow_missing_target=check.role == TargetOrNotFound,
      staged_projection=check.input is Some(_),
    )
    match projected {
      Ok(observed) => observed
      Err(issue) => raise Managed(issue)
    }
  }
  for index, check in original.codec.describe {
    guard observe(
        check,
        false,
        registered_mutation_metadata_slot(index),
        0,
        capture.binding_cid,
      )
      is Verified else {
      raise RejectedTarget
    }
  }
  let (capability, footprint, candidates) = match capture.projection {
    RefusedInput(issue) => raise issue
    AdmittedRows(capability, footprint, candidates) =>
      (capability, footprint, candidates)
  }
  let rows = Array(capacity=candidates.length())
  for ordinal, row in candidates {
    let mut target = None
    for index, check in row.checks {
      match observe(check, true, index + 3, ordinal, row.logical_cid) {
        Verified if check.role == Metadata => ()
        Before(_, _, _) | Absent(_) as observation if check.role != Metadata &&
          target is None => target = Some(observation)
        _ => raise RejectedTarget
      }
    }
    let (before_wire, version_cid, recovery) = match target {
      Some(Before(wire, version, recovery)) if self.plan.kind != "create" =>
        (Some(wire), Some(version), recovery)
      Some(Absent(recovery)) if self.plan.kind == "upsert" =>
        (None, None, recovery)
      None if self.plan.kind == "create" || self.plan.kind == "command" =>
        (None, None, None)
      _ => raise RejectedTarget
    }
    if recovery is Some(original_wire) {
      guard @scalar.admit_utf8_length(
          original_wire,
          original.codec.recipe.max_recovery_bytes,
        )
        is Ok(bytes) &&
        bytes > 0 else {
        raise RejectedTarget
      }
    }
    row.target_recovery_wire = recovery
    rows.push({
      identity_wire: row.selector,
      proposal_wire: row.proposal,
      before_wire,
      version_cid,
    })
  }
  {
    commit_policy: original.codec.commit_policy,
    binding: capture.binding_cid,
    connection: original.site.connection,
    resource: original.selection.resource,
    permissions: self.plan.permissions,
    capability,
    footprint: footprint.stringify(),
    rows: FixedArray::from_array(rows),
  }
}

///|
fn installed_mutation_member_footprint(rows : Array[Json]) -> Json? {
  guard rows.get(0) is Some(Object(first)) else { return None }
  let identities = "provider_object_identity_cids"
  let targets : Array[Json] = []
  for row in rows {
    guard row is Object(fields) &&
      fields.length() == first.length() &&
      fields.get(identities) is Some(Array(current)) &&
      first
      .iter()
      .all(pair => {
        let (key, value) = pair
        key == identities || fields.get(key) == Some(value)
      }) else {
      return None
    }
    targets.append(current)
  }
  let footprint = first.copy()
  footprint[identities] = Json::array(targets)
  Some(Json::object(footprint))
}

///|
fn installed_mutation_recovery_row_wire(
  request : String,
  target : String?,
) -> Json {
  match target {
    None => Json(request)
    Some(wire) => { "target": Json(wire), "request": Json(request) }
  }
}

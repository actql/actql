///|
/// Transport accounts for its original HTTP input buffers on the same
/// constructor quote as the saved row. The connector supplies no secrets.
pub(all) struct NativeSavedCreateTransportSizing {
  secret_bytes : Int32
  response_header_bytes : Int32
  response_buffer : @local.InstalledEffectResponseBuffer
  may_use_credential_command : Bool
}

///|
pub struct NativeRegisteredCreateHttp {
  origin : String
  principal : String
  registration : String
  site : @credential.InstalledCredentialSite
  certificate_authority_path : String?
  credential_environment : String?
  credential_command : @local.InstalledHttpSourceCommandCredential?
  authentication : @connector_io.RestAuth
  max_response_bytes : Int32
}

///|
fn native_registered_create_http(
  site : NativeRegisteredCreateSite,
  principal : String,
  registration : String,
  max_response_bytes : Int32,
  authentication~ : @connector_io.RestAuth = @connector_io.rest_bearer_auth(),
) -> NativeRegisteredCreateHttp {
  {
    origin: site.origin,
    principal,
    registration,
    site: site.credential,
    certificate_authority_path: site.certificate_authority_path,
    credential_environment: site.credential_environment,
    credential_command: site.credential_command,
    authentication,
    max_response_bytes,
  }
}

///|
pub(all) struct NativeRegisteredCreateTransport[Cause] {
  sizing : NativeSavedCreateTransportSizing
  lend : (NativeRegisteredCreateHttp) -> Result[
    @credential_resource.NativeLocalCredentialExchange[Cause],
    NativeLocalInitialHostAttestationIssue,
  ]
  unsent : Cause
  return_transport : async () -> Bool noraise
}

///|
pub fn[Cause] NativeRegisteredCreateTransport::capture_transport(
  self : Self[Cause],
) -> NativeRegisteredCreateTransport[Unit] {
  {
    sizing: self.sizing,
    lend: http => {
      (self.lend)(http).map(exchange => {
        async fn(request, current) noraise {
          match exchange(request, current) {
            Ok(reply) => Ok(reply)
            Err(@effect.DefinitelyNotSent(_)) =>
              Err(@effect.DefinitelyNotSent(()))
            Err(@effect.PossiblySent(_)) => Err(@effect.PossiblySent(()))
          }
        }
      })
    },
    unsent: (),
    return_transport: self.return_transport,
  }
}

///|
priv struct NativeRegisteredCreateExtents {
  recovery : @local.ClientInstalledEffectOperationExtent
  logical_request : @local.ClientInstalledEffectOperationExtent
  finalized_request : @local.ClientInstalledEffectOperationExtent
  row_controls : @execution.ExecutionCapacity
  write : @local.ClientInstalledEffectOperationExtent
  check : @local.ClientInstalledEffectOperationExtent
  confirmation : @local.ClientInstalledEffectOperationExtent
}

///|
priv enum NativeRegisteredCreateRowRole {
  LogicalRequest
  FinalizedRequest
  PreviewTargetRead
  BeforeMutationRead
  RecoveryTargetRead
  Mutation
  ConfirmationRead
  RecoveryConfirmationRead
}

///|
// The registered per-row occurrence order shared by demand and the live loan.
fn NativeRegisteredCreateRowRole::slot(self : Self) -> Int32 {
  match self {
    LogicalRequest => 0
    FinalizedRequest => 1
    PreviewTargetRead => 2
    BeforeMutationRead => 3
    RecoveryTargetRead => 4
    Mutation => 5
    ConfirmationRead => 6
    RecoveryConfirmationRead => 7
  }
}

///|
fn NativeRegisteredCreateExtents::row_extents(
  self : Self,
) -> Array[@local.ClientInstalledEffectOperationExtent] {
  let rows = Array::make(
    NativeRegisteredCreateRowRole::RecoveryConfirmationRead.slot() + 1,
    self.logical_request,
  )
  rows[NativeRegisteredCreateRowRole::LogicalRequest.slot()] = self.logical_request
  rows[NativeRegisteredCreateRowRole::FinalizedRequest.slot()] = self.finalized_request
  rows[NativeRegisteredCreateRowRole::PreviewTargetRead.slot()] = self.check
  rows[NativeRegisteredCreateRowRole::BeforeMutationRead.slot()] = self.check
  rows[NativeRegisteredCreateRowRole::RecoveryTargetRead.slot()] = self.check
  rows[NativeRegisteredCreateRowRole::Mutation.slot()] = self.write
  rows[NativeRegisteredCreateRowRole::ConfirmationRead.slot()] = self.confirmation
  rows[NativeRegisteredCreateRowRole::RecoveryConfirmationRead.slot()] = self.confirmation
  rows
}

///|
fn native_registered_create_extents(
  recipe : @installed_effect.InstalledHttpEffectSavedCreateRecipe,
  limits : @checkpoint.WireLimits,
  transport : NativeSavedCreateTransportSizing,
) -> NativeRegisteredCreateExtents? {
  let storage = native_client_effect_storage_limits()
  let control = storage.control_wire_limits()
  let write = recipe.write
  let read = recipe.target_read
  let capacities = @local.installed_standard_create_request_recipe_capacities(
    Some(recipe.constructors),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    write.max_request_bytes,
    write.max_response_bytes,
    read.max_request_bytes,
    read.max_response_bytes,
    false,
    transport.secret_bytes,
    "Authorization: Bearer ".length(),
    transport.response_header_bytes,
    storage.response_bytes,
    control.max_nodes,
    control.max_depth,
    recipe.metadata_units,
    control_wire_bytes=Some(control.max_wire_bytes),
    response_buffer=transport.response_buffer,
  )
  guard capacities
    is Ok(
      [
        fixed,
        per_row,
        logical_capacity,
        write_capacity,
        row_controls,
        check_capacity,
        finalized_capacity,
        confirm_capacity,
      ],
    ) else {
    return None
  }
  let physical = (request : @connector_io.Request, capacity) => {
    @local.prepare_installed_effect_operation_extent(
      request.operation,
      capacity,
      request.max_request_bytes.to_int64() +
      request.max_response_bytes.to_int64() +
      1L,
      true,
    )
  }
  guard @local.prepare_installed_effect_host_input_capture_recipe_extent(
      write.operation,
      [fixed, per_row],
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(recovery) &&
    @local.prepare_installed_effect_operation_extent(
      write.operation,
      logical_capacity,
      0L,
      false,
    )
    is Ok(logical_request) &&
    @local.prepare_installed_effect_operation_extent(
      write.operation,
      finalized_capacity,
      0L,
      false,
    )
    is Ok(finalized_request) &&
    physical(write, write_capacity) is Ok(write) &&
    physical(read, check_capacity) is Ok(check) &&
    physical(read, confirm_capacity) is Ok(confirmation) else {
    return None
  }
  Some({
    recovery,
    logical_request,
    finalized_request,
    row_controls,
    write,
    check,
    confirmation,
  })
}

///|
pub fn prepare_registered_create_operation_demand(
  prepared : @host.PreparedClientEffectComputation,
  stage_index : Int32,
  effect_id : String,
  create : @installed_effect.InstalledHttpEffectCreate,
  wire_limits : @checkpoint.WireLimits,
  transport_sizing : NativeSavedCreateTransportSizing,
) -> Result[
  @local.ClientInstalledEffectOperationDemand,
  @local.ClientInstalledManagedRunIssue,
] {
  guard native_registered_create_extents(
      create.recipe,
      wire_limits,
      transport_sizing,
    )
    is Some(operations) else {
    return Err(Unsupported)
  }
  @local.prepare_installed_effect_operation_demand_with_controls(
    prepared,
    stage_index,
    effect_id,
    [operations.recovery, operations.recovery],
    operations.row_extents(),
    operations.row_controls,
  )
}

///|
fn portable_saved_effect_http_request(
  origin : String,
  source : @connector_io.Request,
) -> Result[
  (
    NativeOperatorEffectHttpRequest,
    @credential_resource.NativeCredentialOperation,
  ),
  NativeLocalInitialHostAttestationIssue,
] {
  let request : NativeOperatorEffectHttpRequest = {
    operation: source.operation,
    verb: source.verb.name(),
    path: source.path,
    body: @utf8.decode(source.body) catch {
      _ => return Err(HostAttestationUnavailable)
    },
  }
  guard request.physical_method() is Some(verb) &&
    @connector_io.credential_request_headers(source.headers) is Ok(headers) &&
    @connector_io.credential_response_header_names(source.response_headers)
    is Some(response_headers) else {
    return Err(HostAttestationUnavailable)
  }
  Ok(
    (
      request,
      {
        resource_origin: origin,
        operation: source.operation,
        path: source.path,
        credential: HostResolver,
        verb,
        max_request_bytes: source.max_request_bytes,
        request_headers: Some(headers),
        response_headers: Some(response_headers),
      },
    ),
  )
}

///|
fn[Reply, Cause] portable_saved_effect_read(
  origin : String,
  resource : String,
  source : @connector_io.Request,
  extent : @local.ClientInstalledEffectOperationExtent,
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  project : (@connector_io.Receipt) -> Result[
    Reply,
    NativeLocalInitialHostAttestationIssue,
  ],
) -> Result[
  NativeRegisteredEffectRead[Reply, Cause],
  NativeLocalInitialHostAttestationIssue,
] {
  portable_saved_effect_http_request(origin, source).map(pair => {
    let (request, operation) = pair
    {
      resource,
      request,
      operation,
      extent,
      exchange,
      project: response => project(response.http_receipt()),
    }
  })
}

///|
fn saved_registered_create_outcome(
  outcome : Json,
  limits : @checkpoint.WireLimits,
) -> String? {
  try {
    let value = @canonical.from_json(
      outcome,
      limits.max_nodes,
      limits.max_depth,
      limits.max_wire_bytes,
      data_keys=true,
    )
    Some(
      @canonical.stringify_value(
        value,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ),
    )
  } catch {
    _ => None
  }
}

///|
/// Drive the adopted Create through the same claim, checks and durable
/// response handling as every registered Effect. The caller lends HTTP only.
fn[Cause] NativeRegisteredEffectRecoveryRead::prepare_saved_create(
  self : Self,
  material : NativeRegisteredEffectSavedCreateMaterial,
  transport : NativeRegisteredCreateTransport[Cause],
) -> Result[
  NativeRegisteredEffectApplication[Cause],
  NativeLocalInitialHostAttestationIssue,
] {
  let codec = material.codec
  guard native_registered_create_extents(
      codec.recipe,
      self.wire_limits,
      transport.sizing,
    )
    is Some(extents) &&
    (self.reserve)(extents.recovery, self.wire_limits.max_wire_bytes) else {
    return Err(HostAttestationJournal(CapacityExceeded))
  }
  let rows = Array(capacity=self.rows.length())
  let logical = Array::make(self.rows.length(), Json::null())
  for index, original in self.rows {
    guard (self.after_value)(index) is Some(value) &&
      (codec.restore_row)(
        material.recovery,
        self.rows.length(),
        original.source_index,
        value,
        original.dispatch_key_cid,
      )
      is Some(row) &&
      row.target_resource == codec.recipe.target_resource &&
      logical.get(original.source_index) is Some(Null) else {
      return Err(HostAttestationOriginal(CustodyLost))
    }
    logical[original.source_index] = Json(row.logical_request_cid)
    rows.push(row)
  }
  let capability = @installed_effect.installed_row_effect_capability_value(
    material.registration,
    codec.revision,
    material.runtime_bundle_cid,
    self.selected_effect.binding_cid,
    material.site.connection,
    codec.resource,
    self.selected_effect.mapping_cid,
    codec.recipe.write.operation,
    logical,
  )
  guard @installed_effect.installed_http_effect_value_cid(capability) ==
    Some(self.selected_effect.capability_cid) else {
    return Err(HostAttestationOriginal(CustodyLost))
  }
  let exchange = match
    (transport.lend)(
      native_registered_create_http(
        material.site,
        material.profile.documents.principal,
        material.registration,
        Int32::max(
          codec.recipe.write.max_response_bytes,
          codec.recipe.target_read.max_response_bytes,
        ),
      ),
    ) {
    Ok(exchange) => exchange
    Err(issue) => return Err(issue)
  }
  let observed = Ref(None)
  let outcome_wire = outcome => {
    saved_registered_create_outcome(outcome, self.wire_limits)
  }
  Ok({
    extent: extents.write,
    confirmation_extent: Some(extents.confirmation),
    member_checks: [],
    row_checks: [
      {
        extent: extents.check,
        checks_target: true,
        prepare: (ordinal, _) => {
          let row = rows[ordinal]
          portable_saved_effect_read(
            material.site.origin,
            row.target_resource,
            row.target_read,
            extents.check,
            exchange,
            receipt => {
              match (row.target_current)(receipt.response) {
                Some(current) => Ok(current)
                None => Err(HostAttestationUnavailable)
              }
            },
          )
        },
      },
    ],
    request: ordinal => {
      let row = rows[ordinal]
      portable_saved_effect_http_request(material.site.origin, row.request).map(pair => {
          let (request, operation) = pair
          {
            authority: material.site.credential.issuer,
            registration: material.registration,
            connection: material.site.connection,
            revision: codec.revision,
            resource: codec.resource,
            request_cid: row.request_cid,
            dispatch_key_cid: self.rows[ordinal].dispatch_key_cid,
            original_membership_cid: self.selected_effect.member_cid,
            profile_selection: Some(material.profile),
            request,
            operation,
            response_bytes: row.request.max_response_bytes,
          }
        },
      )
    },
    exchange: (_, _, _) => {
      async fn(request, current) noraise {
        observed.val = None
        let outcome = exchange(request, current)
        if outcome is Ok(reply) {
          observed.val = Some((request.use_cid, reply.headers))
        }
        outcome
      }
    },
    unsent: transport.unsent,
    project: (ordinal, response) => {
      guard rows.get(ordinal) is Some(row) else {
        return Err(HostAttestationUnavailable)
      }
      let headers = match observed.val {
        Some((use_cid, headers)) if use_cid == response.use_cid =>
          Some(headers.map(header => (header.name, header.value)))
        _ => None
      }
      observed.val = None
      match (row.project)(response.status_code, headers, response.body) {
        Terminal(outcome) =>
          match outcome_wire(outcome) {
            Some(wire) => Ok(RegisteredObserved(RegisteredTerminal(wire)))
            None => Err(HostAttestationUnavailable)
          }
        Confirm(confirmation) if codec.recipe.confirmation_resource ==
          Some(confirmation.resource) =>
          portable_saved_effect_read(
            material.site.origin,
            confirmation.resource,
            confirmation.request,
            extents.confirmation,
            exchange,
            receipt => {
              match (confirmation.project)(receipt.response) {
                Some(outcome) =>
                  match outcome_wire(outcome) {
                    Some(wire) => Ok(RegisteredObserved(wire))
                    None => Err(HostAttestationUnavailable)
                  }
                None => Ok(RegisteredOutcomeUnresolved)
              }
            },
          ).map(value => RegisteredObserved(RegisteredConfirmation(value)))
        Confirm(_) => Err(HostAttestationUnavailable)
        Unresolved => Ok(RegisteredOutcomeUnresolved)
      }
    },
    return_transport: transport.return_transport,
  })
}

///|
priv struct NativeRegisteredCreateCapture {
  plan : NativeRegisteredCreatePlan
  runtime_cid : String
  rows : Array[(@installed_effect.InstalledHttpEffectCreateRow, Json)]
  preview : NativeLocalRegisteredEffectPreviewTarget
}

///|
fn NativeRegisteredCreatePlan::capture_rows(
  self : Self,
  runtime_cid : String,
  proposals : Array[(String, String)],
  construction : NativeLocalEffectCaptureConstruction,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> NativeRegisteredCreateCapture raise NativeLocalEffectPreviewIssue {
  let limits = native_checkpoint_limits()
  let codec = self.codec
  let (inventory, retained) = construction.fund_create_row_inventory(
    proposals, limits, 0L, report,
  )
  let rows = Array(capacity=inventory.length())
  let preview_rows = Array(capacity=inventory.length())
  let logical = Array(capacity=inventory.length())
  let mut retained = retained
  for (source_index, identity_wire) in inventory {
    let proposal_wire = proposals[source_index].1
    retained = construction.fund_preview_target_row(
      proposal_wire, retained, report,
    )
    let proposal = native_local_effect_preview_json(proposal_wire)
    guard proposal is Object(fields) && fields.get("value") is Some(value) else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    let original = @canonical.from_json(
      value,
      limits.max_nodes,
      limits.max_depth,
      limits.max_wire_bytes,
      data_keys=true,
    ) catch {
      _ => raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    guard (codec.prepare_row)(original) is Some(row) &&
      row.target_resource == codec.recipe.target_resource else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    logical.push(Json(row.logical_request_cid))
    rows.push((row, value))
    preview_rows.push({
      identity_wire,
      proposal_wire,
      before_wire: None,
      version_cid: None,
    })
  }
  let capability = @installed_effect.installed_row_effect_capability_value(
    self.installation.registration,
    codec.revision,
    runtime_cid,
    self.binding_cid,
    self.site.connection,
    codec.resource,
    self.mapping_cid,
    codec.recipe.write.operation,
    logical,
  )
  guard @installed_effect.installed_http_effect_value_cid(capability)
    is Some(capability) else {
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  {
    plan: self,
    runtime_cid,
    rows,
    preview: {
      commit_policy: AccountDecision,
      binding: self.binding_cid,
      connection: self.site.connection,
      resource: codec.resource,
      permissions: @environment.mapping_permission_names(self.mapping_policy),
      capability,
      footprint: codec.footprint.stringify(),
      rows: FixedArray::from_array(preview_rows),
    },
  }
}

///|
fn NativeRegisteredCreateCapture::seal_recovery(
  self : Self,
  keys : FixedArray[@effect.EffectDispatchKey],
) -> @host.EffectConnectorRecovery raise NativeLocalFileEffectTargetIssue {
  guard keys.length() == self.rows.length() else { raise RequestUnavailable }
  let limits = native_checkpoint_limits()
  let rows = Array(capacity=keys.length())
  let binding = self.plan.codec.recovery_binding
  let mut remaining = limits.max_wire_bytes -
    binding.stringify().length() -
    self.runtime_cid.length() -
    6
  for index, (row, value) in self.rows {
    guard (row.finalize)(@effect.effect_dispatch_key_cid(keys[index]))
      is Some((cid, request)) else {
      raise RequestUnavailable
    }
    let entry : Json = [Json(cid), value, request]
    guard @scalar.admit_utf8_length(entry.stringify(), remaining) is Ok(bytes) else {
      raise RequestUnavailable
    }
    remaining -= bytes + 1
    rows.push(entry)
  }
  let envelope : Json = [binding, Json::array(rows), Json(self.runtime_cid)]
  let wire = envelope.stringify()
  guard @scalar.admit_utf8_length(wire, limits.max_wire_bytes) is Ok(_) &&
    @sha.text_hex(wire) is Ok(hash) else {
    raise RequestUnavailable
  }
  {
    kind: @http_effects.installed_http_effect_saved_row_wire_kind,
    observation_cid: "sha256:" + hash,
    wire,
  }
}

///|
pub(all) struct NativeRegisteredCreateSubmission {
  plan : NativeRegisteredCreatePlan
  runtime : NativeLocalPackagedRuntime
  transport : NativeRegisteredCreateTransport[Unit]
  close_key : NativeLocalHttpSourceCleanup
  diagnostic_ceiling : Int32
}

///|
pub async fn NativeRegisteredCreateSubmission::return_observation(
  self : Self,
) -> Bool noraise {
  let transport = (self.transport.return_transport)()
  let key = self.close_key.close()
  transport && key
}

///|
fn NativeLocalStoreOperation::registered_effect_read_current(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  input : NativeLocalRegisteredEffectTargetInput,
  resource : String,
  connection : String,
) -> Bool {
  let journal = self.receiver.capture
  self.with_original_source_control_read(capture => {
    physical_equal(capture, journal) &&
    (input.current)() &&
    policy.effect_target_read_current(
      capture,
      input.request,
      connection,
      resource,
      input.target_reads,
    )
  })
  is Ok(true)
}

///|
fn[T] NativeLocalStoreOperation::with_create_preparation_read(
  self : Self,
  action : () -> Result[T, NativeLocalFileEffectTargetIssue],
) -> T raise NativeLocalFileEffectTargetIssue {
  match self.with_original_work_read(_ => action(), _ => Ok(()), () => ()) {
    Ok((Ok(value), Ok(_))) => value
    Ok((Err(issue), _)) => raise issue
    _ => raise ObservationUnavailable
  }
}

///|
async fn NativeRegisteredCreateSubmission::observe_target(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  input : NativeLocalRegisteredEffectTargetInput,
  capture : NativeRegisteredCreateCapture,
  primitives : @filesystem.LocalRootPrimitives?,
) -> NativeLocalRegisteredEffectPreviewTarget raise NativeLocalFileEffectTargetIssue {
  let journal = operation.receiver.capture
  let codec = self.plan.codec
  let site = self.plan.site.credential
  let origin = self.plan.site.origin
  let invocation_cid = @publication.publication_contract_identity(
    input.invocation,
  )
  guard policy.principal == self.plan.installation.principal else {
    raise RejectedTarget
  }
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
    .map_err(_ => NativeLocalFileEffectTargetIssue::ObservationUnavailable)
    .bind(issuer => {
      (self.transport.lend)(
        native_registered_create_http(
          self.plan.site,
          policy.principal,
          self.plan.installation.registration,
          codec.recipe.target_read.max_response_bytes,
        ),
      )
      .map(physical => (issuer, physical))
      .map_err(_ => ObservationUnavailable)
    })
  })
  for ordinal, (row, _) in capture.rows {
    let request = row.target_read
    let current = () => {
      operation.registered_effect_read_current(
        policy,
        input,
        row.target_resource,
        self.plan.site.connection,
      )
    }
    guard current() &&
      portable_saved_effect_http_request(origin, request) is Ok((_, declared)) &&
      @connector_io.credential_request_target(request.path) is Some(target) else {
      raise RejectedTarget
    }
    let dispatch = http_source_binding_cid([
      "actql-effect-preparation-target/0.1",
      invocation_cid,
      self.plan.mapping_cid,
      ordinal.to_string(),
      row.logical_request_cid,
    ])
    let scope : @credential_resource.NativeCredentialScope = {
      principal: policy.principal,
      namespace_id: site.namespace_id,
      environment: site.environment,
      site_key: site.site_key,
      site_generation: site.site_generation,
      runtime_bundle_cid: capture.runtime_cid,
      connector_registration: self.plan.installation.registration,
      connector_revision: codec.revision,
      resource_origin: origin,
      operation: request.operation,
      run_invocation_cid: invocation_cid,
      task_attempt: 1,
      dispatch_request_cid: dispatch,
    }
    let confirmed = operation.observe_registered_effect_preparation_http(
      input,
      issuer,
      declared,
      scope,
      target,
      request,
      physical,
      self.transport.return_transport,
      current,
      (_, receipt, _) => (row.target_current)(receipt.response),
      per_row=true,
      slot=NativeRegisteredCreateRowRole::PreviewTargetRead.slot(),
      ordinal~,
    )
    guard confirmed else { raise RejectedTarget }
  }
  capture.preview
}

///|
/// Observe a declared read through the original issuer and the same bounded
/// physical transport used by the registered Effect. Project the admitted
/// response while the operation still owns its backing.
async fn[T] NativeLocalStoreOperation::observe_registered_effect_preparation_http(
  self : Self,
  input : NativeLocalRegisteredEffectTargetInput,
  issuer : @credential_resource.NativeSourceReadCredentialIssuer,
  declared : @credential_resource.NativeCredentialOperation,
  scope : @credential_resource.NativeCredentialScope,
  target : @connector_io.CredentialRequestTarget,
  request : @connector_io.Request,
  physical : @credential_resource.NativeLocalCredentialExchange[Unit],
  return_transport : async () -> Bool noraise,
  current : () -> Bool,
  project : (
    @local.ClientInstalledEffectOperationBorrow,
    @connector_io.Receipt,
    Bool,
  ) -> T?,
  per_row~ : Bool,
  slot~ : Int32,
  ordinal~ : Int32,
  allow_missing_target~ : Bool = false,
  staged_projection~ : Bool = false,
) -> T raise NativeLocalFileEffectTargetIssue {
  let grant = self.with_create_preparation_read(() => {
    issuer.prepare(scope, 1).map_err(_ => ObservationUnavailable)
  })
  guard @credential_resource.install_native_remote_credential_exchange_service(
      issuer.database,
      [declared],
      _ => current(),
      (claimed, use_id, _) => {
        if !physical_equal(claimed, grant.grant()) {
          return Err(AccessDenied)
        }
        grant.retain_for_use(use_id)
      },
      _ => Ok(()),
    )
    is Ok(service) else {
    raise ObservationUnavailable
  }
  // Issuer and service admission can both refuse before a transport exists.
  // Only borrow the occurrence once it has a matching return path below.
  let body = match
    @local.borrow_installed_effect_operation(
      input.managed,
      input.prepared,
      input.request,
      input.plan,
      input.member_index,
      per_row,
      slot,
      ordinal,
      request.operation,
    ) {
    Ok(body) => body
    Err(issue) => raise Managed(issue)
  }
  let observed = @credential_resource.observe_native_remote_credential_exchange(
    service,
    grant.grant(),
    "target",
    scope,
    { route: ExactPath, target, },
    request.body,
    current,
    (request, guarded) => {
      if !guarded() ||
        @local.start_installed_effect_operation(body) is Err(_) ||
        @local.charge_installed_effect_operation(
          body,
          request.body.length().to_int64(),
        )
        is Err(_) {
        return Err(@effect.DefinitelyNotSent(()))
      }
      physical(request, guarded)
    },
    bytes => {
      @local.charge_installed_effect_operation(body, bytes.length().to_int64())
    },
    allow_missing_target~,
  )

  // The receipt retains the owned response after joining the same transport.
  // Staged decoders can reuse the receive workspace only after that return.
  let early_return = if staged_projection {
    Some(return_transport())
  } else {
    None
  }
  let projected = observed.map(pair => {
    let (response, charged) = pair
    if charged is Ok(_) && early_return != Some(false) && current() {
      project(body, response.http_receipt(), early_return == Some(true))
    } else {
      None
    }
  })
  let returned = match early_return {
    Some(returned) => returned
    None => return_transport()
  }
  guard @local.retire_installed_effect_operation(body, returned) is Ok(true) else {
    raise CleanupPending
  }
  // A target observation borrows the same single-use Source credential as
  // other physical reads. Hand it to this Run's stop transaction only after
  // transport return, even when projection refuses the received evidence.
  if grant.returned(declared.verb) is Some(held) {
    input.returned_source_credentials.push(held)
  }
  match projected {
    Ok(Some(value)) => value
    Ok(None) => raise RejectedTarget
    Err(_) => raise ObservationUnavailable
  }
}

///|
/// Transport accounts for its original HTTP input buffers on the same
/// constructor quote as the saved row. The connector supplies no secrets.
pub(all) struct NativeSavedCreateTransportSizing {
  secret_bytes : Int32
  response_header_bytes : Int32
  response_read_quantum : Int32
}

///|
priv struct NativeSavedCreateExtents {
  recovery : @local.ClientInstalledEffectOperationExtent
  write : @local.ClientInstalledEffectOperationExtent
  check : @local.ClientInstalledEffectOperationExtent
  confirmation : @local.ClientInstalledEffectOperationExtent
}

///|
fn native_saved_create_extents(
  recipe : @connector.InstalledHttpEffectSavedCreateRecipe,
  limits : @checkpoint.WireLimits,
  transport : NativeSavedCreateTransportSizing,
) -> NativeSavedCreateExtents? {
  let storage = native_client_effect_storage_limits()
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
    Int32::max(storage.ledger.max_wire_bytes, storage.response_bytes),
    Int32::max(storage.ledger.max_nodes, storage.receipt.max_nodes),
    Int32::max(storage.ledger.max_depth, storage.receipt.max_depth),
    recipe.metadata_units,
    response_read_quantum=transport.response_read_quantum,
  )
  guard capacities
    is Ok(
      [
        fixed,
        per_row,
        _,
        write_capacity,
        _,
        check_capacity,
        _,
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
    physical(write, write_capacity) is Ok(write) &&
    physical(read, check_capacity) is Ok(check) &&
    physical(read, confirm_capacity) is Ok(confirmation) else {
    return None
  }
  Some({ recovery, write, check, confirmation, })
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
  project : (@connector_io.Response) -> Reply?,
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
      project: response => project(response.http_receipt().response),
    }
  })
}

///|
/// Drive the adopted Create through the same claim, checks and durable
/// response handling as every registered Effect. The caller lends HTTP only.
pub fn[Cause] NativeRegisteredEffectRecoveryRead::prepare_saved_create(
  self : Self,
  documents : Array[NativeLocalAdoptedHttpsEffectDocuments],
  sizing : NativeSavedCreateTransportSizing,
  lend : (NativeRegisteredEffectSavedCreateMaterial) -> Result[
    @credential_resource.NativeLocalCredentialExchange[Cause],
    NativeLocalInitialHostAttestationIssue,
  ],
  unsent : Cause,
  return_transport : async () -> Bool noraise,
) -> Result[
  NativeRegisteredEffectApplication[Cause],
  NativeLocalInitialHostAttestationIssue,
] {
  let mut selected = None
  for document in documents {
    match (self.bind_saved_create)(document) {
      Ok(None) => ()
      Ok(Some(material)) if selected is None => selected = Some(material)
      Ok(Some(_)) => return Err(HostAttestationOriginal(CustodyLost))
      Err(issue) => return Err(HostAttestationOriginal(issue))
    }
  }
  guard selected is Some(material) else {
    return Err(HostAttestationUnavailable)
  }
  let codec = material.codec
  guard native_saved_create_extents(codec.recipe, self.wire_limits, sizing)
    is Some(extents) &&
    (self.reserve)(extents.recovery, self.wire_limits.max_wire_bytes) else {
    return Err(HostAttestationJournal(CapacityExceeded))
  }
  let rows = Array(capacity=self.rows.length())
  let logical = Array::make(self.rows.length(), Json::null())
  for index, original in self.rows {
    guard (self.after_value)(index) is Some(value) &&
      (codec.restore_row)(
        original.source_index,
        value,
        original.dispatch_key_cid,
      )
      is Some(row) &&
      logical.get(original.source_index) is Some(Null) else {
      return Err(HostAttestationOriginal(CustodyLost))
    }
    logical[original.source_index] = Json(row.logical_request_cid)
    rows.push(row)
  }
  let capability = @connector.installed_row_effect_capability_value(
    material.registration,
    codec.revision,
    codec.original_runtime_cid,
    self.selected_effect.binding_cid,
    codec.connection,
    codec.resource,
    self.selected_effect.mapping_cid,
    codec.recipe.write.operation,
    logical,
  )
  guard @connector.installed_http_effect_value_cid(capability) ==
    Some(self.selected_effect.capability_cid) else {
    return Err(HostAttestationOriginal(CustodyLost))
  }
  let exchange = match lend(material) {
    Ok(exchange) => exchange
    Err(issue) => return Err(issue)
  }
  let observed = Ref(None)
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
            codec.origin,
            row.target_resource,
            row.target_read,
            extents.check,
            exchange,
            row.target_current,
          )
        },
      },
    ],
    request: ordinal => {
      let row = rows[ordinal]
      portable_saved_effect_http_request(codec.origin, row.request).map(pair => {
        let (request, operation) = pair
        {
          authority: codec.authority,
          registration: material.registration,
          connection: codec.connection,
          revision: codec.revision,
          resource: codec.resource,
          request_cid: row.request_cid,
          dispatch_key_cid: self.rows[ordinal].dispatch_key_cid,
          profile_selection: Some(material.profile),
          request,
          operation,
          response_bytes: row.request.max_response_bytes,
        }
      })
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
    unsent,
    project: (ordinal, response) => {
      let headers = match observed.val {
        Some((use_cid, headers)) if use_cid == response.use_cid =>
          Some(headers.map(header => (header.name, header.value)))
        _ => None
      }
      observed.val = None
      match
        (rows[ordinal].project)(response.status_code, headers, response.body) {
        Terminal(wire) => Ok(RegisteredTerminal(wire))
        Confirm(confirmation) =>
          portable_saved_effect_read(
            codec.origin,
            confirmation.resource,
            confirmation.request,
            extents.confirmation,
            exchange,
            confirmation.project,
          ).map(value => RegisteredConfirmation(value))
        Unresolved => Err(HostAttestationUnavailable)
      }
    },
    return_transport,
  })
}

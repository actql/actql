///|
priv struct NativeEffectMutationPreparedRow {
  delivery : @installed_effect.InstalledEffectMutationDelivery
  checks : FixedArray[@installed_effect.InstalledEffectMutationRead]
  wire : NativeRegisteredEffectHttpRow
}

///|
fn NativeRegisteredMutationOriginal::prepare_saved_rows(
  self : Self,
  journal : NativeLocalJournalCapture,
  input : NativeRegisteredEffectRecoveryRead,
  profile : NativeRegisteredEffectProfileSelection,
) -> Result[
  Array[NativeEffectMutationPreparedRow],
  NativeLocalInitialHostAttestationIssue,
] {
  journal
  .with_original_journal_queries((_, queries) => {
    guard queries.operation_access().reads.http_effect_original_funding()
      is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    let rows = Array(capacity=input.rows.length())
    for ordinal, row in input.rows {
      guard (input.current)() &&
        profile.saved_request(ordinal) is Some(saved) &&
        saved.dispatch_key_cid == row.dispatch_key_cid &&
        row.guard_version_cid is Some(_) else {
        return Err(CustodyLost)
      }
      let approved : @installed_effect.InstalledEffectApprovedRow = {
        connector_id: self.connector_id,
        site_scope: self.site_scope,
        origin: self.site.origin,
        resource: self.selection.resource,
        mapping_ref: self.selection.mapping_ref,
        mapping_cid: self.selection.mapping_cid,
        value_wire: saved.value_wire,
        selector_wire: saved.selector_wire,
        dispatch_key_cid: saved.dispatch_key_cid,
      }
      let delivery = match (self.codec.prepare)(approved, fund) {
        Ok(value) => value
        Err(issue) => return Err(local_effect_declaration_issue(issue))
      }
      guard delivery.original.logical_cid == saved.logical_cid &&
        delivery.original.request_cid == saved.request_cid &&
        delivery.original.body == saved.body &&
        delivery.request.operation == self.codec.recipe.operation &&
        portable_saved_effect_http_request(self.site.origin, delivery.request)
        is Ok((request, operation)) else {
        return Err(CustodyLost)
      }
      let checks = match (self.codec.target_checks)(saved.selector_wire, fund) {
        Ok(value) => value
        Err(issue) => return Err(local_effect_declaration_issue(issue))
      }
      rows.push({
        delivery,
        checks,
        wire: {
          authority: self.site.credential.issuer,
          registration: self.installation.registration,
          connection: self.site.connection,
          revision: self.codec.revision,
          resource: self.selection.resource,
          request_cid: saved.request_cid,
          dispatch_key_cid: row.dispatch_key_cid,
          profile_selection: Some(profile),
          request,
          operation: {
            ..operation,
            credential: SecretFile(self.site.credential_environment),
          },
          response_bytes: delivery.request.max_response_bytes,
        },
      })
    }
    Ok(rows)
  })
  .map_err(issue => HostAttestationOriginal(issue))
}

///|
fn[Cause] NativeRegisteredMutationOriginal::saved_read(
  self : Self,
  check : @installed_effect.InstalledEffectMutationRead,
  extent : @local.ClientInstalledEffectOperationExtent,
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  guard_version : String?,
) -> Result[
  NativeRegisteredEffectRead[Bool, Cause],
  NativeLocalInitialHostAttestationIssue,
] {
  portable_saved_effect_read(
    self.site.origin,
    check.resource,
    check.request,
    extent,
    exchange,
    response => {
      match (check.project)(response) {
        Some(Verified) if !check.checks_target => Some(true)
        Some(Before(_, version)) if check.checks_target =>
          Some(guard_version == Some(version))
        _ => None
      }
    },
  ).map(read => {
    ..read,
    operation: {
      ..read.operation,
      credential: SecretFile(self.site.credential_environment),
    },
  })
}

///|
fn[Cause] NativeRegisteredMutationOriginal::prepare_saved_mutation(
  self : Self,
  journal : NativeLocalJournalCapture,
  input : NativeRegisteredEffectRecoveryRead,
  transport : NativeRegisteredCreateTransport[Cause],
) -> Result[
  NativeRegisteredEffectApplication[Cause],
  NativeLocalInitialHostAttestationIssue,
] {
  guard native_effect_mutation_extents(
      self.codec,
      self.binding_units,
      input.wire_limits,
      transport.sizing,
    )
    is Some(extents) &&
    (input.reserve)(extents.recovery, input.wire_limits.max_wire_bytes) else {
    return Err(HostAttestationJournal(CapacityExceeded))
  }
  guard input.rows.length() > 0 &&
    input.rows.length() <= self.codec.recipe.max_rows &&
    @scalar.admit_utf8_length(
      input.recovery.wire,
      self.codec.recipe.max_recovery_bytes,
    )
    is Ok(_) &&
    @sha.text_hex(input.recovery.wire).map(hash => "sha256:" + hash) ==
    Ok(input.recovery.observation_cid) else {
    return Err(HostAttestationOriginal(CustodyLost))
  }
  let profile = match (input.bind_profile)(self.installation) {
    Ok(profile) => profile
    Err(issue) => return Err(HostAttestationOriginal(issue))
  }
  let rows = match self.prepare_saved_rows(journal, input, profile) {
    Ok(rows) => rows
    Err(issue) => return Err(issue)
  }
  let physical = match
    (transport.lend)(
      native_registered_create_http(
        self.site,
        self.installation.principal,
        self.installation.registration,
        self.codec.recipe.max_response_bytes,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let exchange = async fn(
    request : @credential_resource.NativeLocalCredentialExchangeRequest,
    current : () -> Bool,
  ) noraise {
    // The retained Linked request binds the adopted environment name.
    // Only the transport scoped to that same Site resolves its value.
    if request.credential != SecretFile(self.site.credential_environment) {
      return Err(@effect.DefinitelyNotSent(transport.unsent))
    }
    physical({ ..request, credential: HostResolver, }, current)
  }
  let member_checks = []
  for check in self.codec.describe {
    guard !check.checks_target &&
      effect_mutation_operation_extent(check.request, extents.metadata)
      is Ok(extent) else {
      return Err(HostAttestationUnavailable)
    }
    match self.saved_read(check, extent, exchange, None) {
      Ok(value) => member_checks.push(value)
      Err(issue) => return Err(issue)
    }
  }
  let row_checks : Array[NativeRegisteredEffectRowCheck[Cause]] = []
  if rows.get(0) is Some(first) {
    for index, check in first.checks {
      let capacity = if check.checks_target {
        extents.target
      } else {
        extents.metadata
      }
      guard effect_mutation_operation_extent(check.request, capacity)
        is Ok(extent) else {
        return Err(HostAttestationUnavailable)
      }
      row_checks.push({
        extent,
        checks_target: check.checks_target,
        prepare: (ordinal, _) => {
          guard rows.get(ordinal).bind(row => row.checks.get(index))
            is Some(current) &&
            current.checks_target == check.checks_target &&
            current.request.operation == check.request.operation else {
            return Err(HostAttestationUnavailable)
          }
          self.saved_read(
            current,
            extent,
            exchange,
            input.rows[ordinal].guard_version_cid,
          )
        },
      })
    }
  }
  Ok({
    extent: extents.mutation,
    confirmation_extent: None,
    member_checks: FixedArray::from_array(member_checks),
    row_checks: FixedArray::from_array(row_checks),
    request: ordinal => {
      match rows.get(ordinal) {
        Some(row) => Ok(row.wire)
        None => Err(HostAttestationUnavailable)
      }
    },
    exchange: (_, _, _) => exchange,
    unsent: transport.unsent,
    project: (ordinal, response) => {
      guard rows.get(ordinal) is Some(row) &&
        (row.delivery.project)({
          accepted: response.status_code >= 200 && response.status_code < 300,
          status: response.status_code,
          headers: [],
          body: response.body,
        }).bind(outcome => {
          saved_registered_create_outcome(outcome, input.wire_limits)
        })
        is Some(wire) else {
        return Err(HostAttestationUnavailable)
      }
      Ok(RegisteredTerminal(wire))
    },
    return_transport: transport.return_transport,
  })
}

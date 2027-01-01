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
priv struct NativeEffectMutationPreparedRow {
  delivery : @installed_effect.InstalledEffectMutationDelivery
  row_preview_cid : String
  checks : FixedArray[@installed_effect.InstalledEffectMutationRead]
  wire : NativeRegisteredEffectHttpRow
}

///|
fn NativeRegisteredMutationOriginal::prepare_saved_rows(
  self : Self,
  journal : NativeLocalJournalCapture,
  input : NativeRegisteredEffectRecoveryRead,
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
    guard (input.checked_preview)() is Some(preview) else {
      return Err(CustodyLost)
    }
    let requests = match
      registered_mutation_saved_requests(
        self.codec.recovery,
        self.selection.resource,
        input,
        fund,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let rows = Array(capacity=input.rows.length())
    let binding = self.approved_binding()
    for ordinal, row in input.rows {
      guard (input.current)() &&
        input.selected_effect.accepts_saved_row_guard(preview, row) &&
        @publication.effect_preview_ordered_row_identity(
          preview,
          input.selected_effect.member_index,
          ordinal,
        )
        is Some(row_preview_cid) &&
        @publication.effect_preview_ordered_row_correlation_wire(
          preview,
          input.selected_effect.member_index,
          ordinal,
        )
        is Some(selector_wire) &&
        @decode.element_at(requests, row.source_index).bind(
          installed_mutation_recovery_row,
        )
        is Some((saved_wire, target_recovery_wire)) else {
        return Err(CustodyLost)
      }
      let value = @publication.effect_preview_ordered_row_intended_value_wire(
        preview,
        input.selected_effect.member_index,
        ordinal,
      )
      let value_wire = match value {
        None if input.selected_effect.kind == "delete" => ""
        Some(value) if input.selected_effect.kind != "delete" => value
        _ => return Err(CustodyLost)
      }
      let approved : @installed_effect.InstalledEffectApprovedRow = {
        value_wire,
        selector_wire,
        dispatch_key_cid: row.dispatch_key_cid,
        target_recovery_wire,
        saved_request_wire: Some(saved_wire),
      }
      let delivery = match
        self.codec.prepare_delivery(binding, approved, fund) {
        Ok(value) => value
        Err(issue) => return Err(local_effect_declaration_issue(issue))
      }
      guard portable_saved_effect_http_request(
          self.site.origin,
          delivery.request,
        )
        is Ok((request, operation)) else {
        return Err(CustodyLost)
      }
      let checks = match
        self.codec.prepare_candidate(value_wire, selector_wire, fund) {
        Ok(candidate) if candidate.logical_cid == delivery.original.logical_cid =>
          candidate.checks
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(local_effect_declaration_issue(issue))
      }
      rows.push({
        delivery,
        row_preview_cid,
        checks,
        wire: {
          authority: self.site.credential.issuer,
          registration: self.installation.registration,
          connection: self.site.connection,
          revision: self.codec.revision,
          resource: self.selection.resource,
          request_cid: delivery.original.request_cid,
          dispatch_key_cid: row.dispatch_key_cid,
          original_membership_cid: input.selected_effect.member_cid,
          profile_selection: None,
          request,
          operation: {
            ..operation,
            credential: self.site.mutation_credential(),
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
fn NativeRegisteredEffectRecoveryMember::accepts_saved_row_guard(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  row : NativeRegisteredEffectRecoveryRow,
) -> Bool {
  row.guard_version_cid is Some(_) ||
  self.kind == "create" ||
  self.kind == "upsert" ||
  (
    self.kind == "command" &&
    @publication.effect_preview_row_states_not_applicable(
      preview,
      self.member_index,
      row.source_index,
    )
  )
}

///|
fn registered_mutation_saved_requests(
  recovery : @installed_effect.InstalledEffectMutationRecovery,
  resource : String,
  input : NativeRegisteredEffectRecoveryRead,
  fund : (Int64, Int64) -> Bool,
) -> Result[@decode.Cursor, NativeLocalAdoptionIssue] {
  guard input.recovery.kind == recovery.kind else { return Err(CustodyLost) }
  let envelope = registered_effect_recovery_cursor(
    input.recovery.wire,
    input.wire_limits,
    fund,
  )
  envelope.bind(envelope => {
    let selected = input.selected_effect
    guard @sha.text_hex(input.recovery.wire).map(hash => "sha256:" + hash) ==
      Ok(input.recovery.observation_cid) &&
      @decode.closed_object(envelope, [
        "version", "binding", "member", "requests",
      ])
      is Ok(fields) &&
      epoch_text(fields, "version") == Some(recovery.envelope_version) &&
      @decode.required(fields, "binding").bind(@decode.open_object)
      is Ok(binding) &&
      epoch_text(binding, "siteBindingCid") == Some(selected.binding_cid) &&
      @decode.required(fields, "member").bind(value => {
        @decode.closed_object(value, [
          "effectId", "memberIndex", "kind", "resource", "mappingRef", "mappingCid",
        ])
      })
      is Ok(descriptor) &&
      epoch_text(descriptor, "effectId") == Some(selected.effect_id) &&
      epoch_text(descriptor, "kind") == Some(selected.kind) &&
      @decode.lookup(descriptor, "memberIndex").bind(value => {
        @decode.safe_integer(value).to_option()
      }) ==
      Some(selected.member_index.to_int64()) &&
      epoch_text(descriptor, "resource") == Some(resource) &&
      epoch_text(descriptor, "mappingRef") == Some(selected.mapping) &&
      epoch_text(descriptor, "mappingCid") == Some(selected.mapping_cid) &&
      @decode.lookup(fields, "requests") is Some(requests) &&
      @decode.array_length(requests) == Some(input.rows.length()) else {
      return Err(CustodyLost)
    }
    Ok(requests)
  })
}

///|
/// Older and unobserved requests carry only their existing provider wire.
fn installed_mutation_recovery_row(
  cursor : @decode.Cursor,
) -> (String, String?)? {
  if @decode.text(cursor) is Ok(request) {
    return Some((request, None))
  }
  guard @decode.closed_object(cursor, ["target", "request"]) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "target") is Some(target) &&
    @decode.nonempty_text_field(fields, "request") is Some(request) else {
    return None
  }
  Some((request, Some(target)))
}

///|
fn[Cause] NativeRegisteredMutationOriginal::saved_read(
  self : Self,
  journal : NativeLocalJournalCapture,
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
      // Both callers project under the original Read. The temporary parser
      // workspace cannot survive the check or invalidate an otherwise live Read.
      match check.input_capacity(response.response.body) {
        Ok(None) => ()
        Ok(Some(extra)) =>
          match
            journal.with_original_journal_queries((_, queries) => {
              queries
              .reserve_metadata_construction(
                extra.retained_bytes,
                extra.execution_bytes,
                native_read_metadata_working_placement(
                  Int64::max(extra.retained_bytes, extra.execution_bytes),
                ),
                optional_limit=true,
                retain_output=false,
              )
              .map_err(issue => Journal(issue))
            }) {
            Ok(true) => ()
            Ok(false) => return Err(HostAttestationJournal(CapacityExceeded))
            Err(issue) => return Err(registered_effect_read_issue(issue))
          }
        Err(_) => return Err(HostAttestationUnavailable)
      }
      match project_registered_mutation_read(check, response) {
        Some(Verified) => Ok(true)
        Some(WriteDenied) => Ok(false)
        Some(Before(_, version, _)) => Ok(guard_version == Some(version))
        Some(Absent(_)) => Ok(guard_version is None)
        _ => Err(HostAttestationUnavailable)
      }
    },
  ).map(read => {
    ..read,
    operation: {
      ..read.operation,
      credential: self.site.mutation_credential(),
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
      self.site.credential_command is Some(_),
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
    is Ok(_) else {
    return Err(HostAttestationOriginal(CustodyLost))
  }
  let profile = match (input.bind_profile)(self.installation) {
    Ok(profile) => profile
    Err(issue) => return Err(HostAttestationOriginal(issue))
  }
  let rows = match self.prepare_saved_rows(journal, input) {
    Ok(rows) => rows
    Err(issue) => return Err(issue)
  }
  let physical = match
    (transport.lend)(
      native_registered_create_http(
        self.site,
        self.installation.principal,
        self.installation.registration,
        extents.max_http_response_bytes,
        authentication=self.authentication,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let exchange = async fn(
    request : @credential_resource.NativeLocalCredentialExchangeRequest,
    current : () -> Bool,
  ) noraise {
    // The retained request binds the adopted Site's credential selection.
    // The scoped transport owns its resolution.
    if request.credential != self.site.mutation_credential() {
      return Err(@effect.DefinitelyNotSent(transport.unsent))
    }
    physical({ ..request, credential: HostResolver, }, current)
  }
  let member_checks = []
  for check in self.codec.describe {
    guard check.role == Metadata &&
      effect_mutation_operation_extent(check, extents.metadata) is Ok(extent) else {
      return Err(HostAttestationUnavailable)
    }
    match self.saved_read(journal, check, extent, exchange, None) {
      Ok(value) => member_checks.push(value)
      Err(issue) => return Err(issue)
    }
  }
  let row_checks : Array[NativeRegisteredEffectRowCheck[Cause]] = []
  if rows.get(0) is Some(first) {
    for index, check in first.checks {
      let capacity = if check.role != Metadata {
        extents.target
      } else {
        extents.metadata
      }
      guard effect_mutation_operation_extent(check, capacity) is Ok(extent) else {
        return Err(HostAttestationUnavailable)
      }
      row_checks.push({
        extent,
        checks_target: check.role != Metadata,
        prepare: (ordinal, _) => {
          guard rows.get(ordinal).bind(row => row.checks.get(index))
            is Some(current) &&
            current.role == check.role &&
            current.request.operation == check.request.operation else {
            return Err(HostAttestationUnavailable)
          }
          self.saved_read(
            journal,
            current,
            extent,
            exchange,
            input.rows[ordinal].guard_version_cid,
          )
        },
      })
    }
  }
  let profile = {
    ..profile,
    saved_mutation_row: Some(ordinal => rows.get(ordinal).map(row => row.wire)),
    member_read_matches: Some((index, resource, request, operation) => {
      guard member_checks.get(index) is Some(read) else { return false }
      read.resource == resource &&
      physical_equal(read.request, request) &&
      physical_equal(read.operation, operation)
    }),
  }
  Ok({
    extent: extents.mutation,
    confirmation_extent: None,
    member_checks: FixedArray::from_array(member_checks),
    row_checks: FixedArray::from_array(row_checks),
    request: ordinal => {
      match rows.get(ordinal) {
        Some(row) => Ok({ ..row.wire, profile_selection: Some(profile), })
        None => Err(HostAttestationUnavailable)
      }
    },
    exchange: (_, _, _) => exchange,
    unsent: transport.unsent,
    project: (ordinal, response) => {
      guard rows.get(ordinal) is Some(row) else {
        return Err(HostAttestationUnavailable)
      }
      guard (row.delivery.project)(row.row_preview_cid, {
          accepted: response.status_code >= 200 && response.status_code < 300,
          status: response.status_code,
          headers: [],
          body: response.body,
        })
        is Some(outcome) else {
        return Ok(RegisteredOutcomeUnresolved)
      }
      guard saved_registered_create_outcome(outcome, input.wire_limits)
        is Some(wire) else {
        return Err(HostAttestationUnavailable)
      }
      Ok(RegisteredObserved(RegisteredTerminal(wire)))
    },
    return_transport: transport.return_transport,
  })
}

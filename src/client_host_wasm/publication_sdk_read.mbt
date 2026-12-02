///|
priv enum SDKReadExport {
  DeliveryStorage
  DeliveryLookup
}

///|
/// Prepare the original first-delivery CAS and offer its exact mutations.
/// The holder stays responsible for this preparation through commit/payload.
pub fn prepare_publication_sdk_read_delivery_storage(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
  observed_at_ms : Int64,
  maximum_scopes : Int64,
) -> Int32 {
  produce_sdk_read_operation(
    nonce,
    handle,
    input,
    run,
    current_configuration,
    DeliveryStorage,
    observed_at_ms,
    maximum_scopes~,
  )
}

///|
/// Existing read-only delivery-attempt response from original Store metadata.
pub fn produce_publication_sdk_delivery_lookup(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
  observed_at_ms : Int64,
) -> Int32 {
  produce_sdk_read_operation(
    nonce,
    handle,
    input,
    run,
    current_configuration,
    DeliveryLookup,
    observed_at_ms,
  )
}

///|
fn produce_sdk_read_operation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
  kind : SDKReadExport,
  observed_at_ms : Int64,
  maximum_scopes~ : Int64 = 0L,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    value.copies.get(input) is Some((slot, physical)) else {
    return -2
  }
  let projection : PublicationCommitExportProjection = match kind {
    DeliveryStorage => SDKReadDeliveryStorage(input, run)
    DeliveryLookup => SDKReadDeliveryLookup(input, run)
  }
  if record.output_closed {
    return -5
  }
  if kind is DeliveryStorage {
    if record.closing || value.closing || value.runtime_closing {
      return -5
    }
    if record.invoked ||
      record.pending ||
      record.produced ||
      record.sdk_first_delivery_workspace is Some(_) {
      return -33
    }
    if @buffers.buffer_output_limit(value.pool, record.slot) != Some(1) {
      return -4
    }
    if record.projection is Some(original) && original != projection {
      return -33
    }
    if !workspace_slot_available(value) {
      return -3
    }
    // Register the interrupted-preparation cleanup role before reserving.
    // The physical writer and offered mutation bytes use their own workspace.
    record.projection = Some(projection)
    record.pending = true
    let workspace = @local_run.reserve_local_sdk_first_delivery_workspace(
      value.root,
    )
    record.pending = false
    match workspace {
      Ok(workspace) => record.sdk_first_delivery_workspace = Some(workspace)
      Err(issue) => return issue_code(@buffers.Resource(issue))
    }
  }
  let prepared = if kind is DeliveryStorage &&
    value.publications.get(record.publication) is None {
    with_saved_sdk_delivery_body(
      value,
      record,
      record,
      run,
      current_configuration,
      [],
      FirstDeliveryPayload,
      (context, read) => {
        let request = match
          begin_sdk_read_request(
            value, record, context, projection, slot, physical, handle, observed_at_ms,
            kind,
          ) {
          Err(code) => return Err(code)
          Ok(request) => request
        }
        record.pending = true
        let admitted = admit_sdk_saved_first_payload(
          value, record, context, current_configuration, read,
        )
        record.pending = false
        admitted.map(_ => (context, request))
      },
      mode=BeforeDeliveryWrite,
    )
  } else {
    let context = match
      original_sdk_read_context(
        value,
        record,
        run,
        current_configuration,
        saved_use=if kind is DeliveryLookup {
          ReconcileDelivery
        } else {
          ContinueDelivery
        },
        request_input=Some(slot),
        closed_read_phase=kind is DeliveryStorage,
      ) {
      Ok(context) => context
      Err(code) => return code
    }
    if record.projection is Some(original) && original != projection {
      return -33
    }
    if record.produced {
      return 0
    }
    begin_sdk_read_request(
      value, record, context, projection, slot, physical, handle, observed_at_ms,
      kind,
    ).map(request => (context, request))
  }
  let (context, (attempt_id, observed_at)) = match prepared {
    Ok(prepared) => prepared
    Err(code) => return code
  }
  let current = context.current
  let sdk = context.sdk
  let finite = context.finite
  let source = context.source
  let commit = context.owner
  let view = context.view
  let result_name = context.result_name
  let format = context.format
  let current_check = context.check_current
  let text = match kind {
    DeliveryStorage => {
      let first = match
        @local_run.prepare_local_sdk_read_delivery_group_for_source(
          source,
          current.account,
          finite,
          context.selection,
          sdk.adoption_cid,
          commit,
          view,
          result_name,
          format,
          attempt_id,
          observed_at,
          8,
          (table, key) => {
            sdk_run_journal_port(
              value,
              current,
              1,
              table,
              key,
              publication=true,
              phase_current=if context.closed_saved_read {
                Some(current_check)
              } else {
                None
              },
            )
          },
          current_check,
          read_group=if context.closed_saved_read {
            Some(targets => {
              with_sdk_ordered_body_bundle(
                value,
                record,
                context,
                targets,
                read => Ok(targets.map(target => read(target.0, target.1))),
                oversized_code=ordinal => if ordinal == 1 { -32 } else { -41 },
                mode=BeforeDeliveryWrite,
              )
            })
          } else {
            None
          },
        ) {
        Ok(first) => first
        Err(Observation(code)) | Err(Store(Observation(code))) => return code
        Err(Store(Preparation(Preflight(_)))) => return -35
        Err(Store(Preparation(Codec(CapacityExceeded)))) => return -4
        Err(Store(Preparation(Expired))) => return -42
        Err(ExistingAttempt) => return -33
        Err(UnresolvedUsage) => return -41
        Err(Store(MissingEvidence)) => return -37
        Err(_) => return -32
      }
      let rows = @local_run.sdk_read_delivery_installation_mutations(first)
      if record.sdk_saved_driver is Some(driver) &&
        !driver.retain_first_delivery(first) {
        return -33
      }
      let saved_journal = if record.sdk_payload_record is Some(_) {
        saved_delivery_journal_reader(value, current)
      } else {
        None
      }
      // The existing-attempt path already returned. Common selects the fixed
      // reservation from the original Write's bounded scope observation.
      record.pending = true
      let offered = match
        first.prepare_first_evidence_reservation(maximum_scopes, (scope, limits) => {
          observe_sdk_delivery_evidence_usage(
            value, record, current, handle, scope, limits,
          )
        }) {
        Ok(reservation) =>
          offer_sdk_delivery_mutations(
            value,
            record,
            current,
            handle,
            rows,
            4,
            reservation=Some(reservation),
          )
        Err(Observation(code)) => Err(code)
        Err(Store(Preparation(Codec(CapacityExceeded)))) => Err(-4)
        Err(UnresolvedUsage) => Err(-41)
        Err(_) => Err(-32)
      }
      record.pending = false
      match offered {
        Err(code) => return code
        Ok(serial) if serial > 0L => {
          record.sdk_delivery_write = (serial, saved_journal)
          if record.sdk_saved_driver is None {
            record.sdk_delivery_first = Some(first)
          }
          record.produced = true
          return 0
        }
        Ok(_) => return -41
      }
    }
    DeliveryLookup =>
      match
        @local_run.local_sdk_read_delivery_lookup_wire_for_source(
          source,
          current.account,
          finite,
          context.selection,
          sdk.adoption_cid,
          commit,
          view,
          result_name,
          format,
          attempt_id,
          8,
          (table, key) => {
            sdk_run_journal_port(
              value,
              current,
              1,
              table,
              key,
              publication=true,
            )
          },
          current_check,
        ) {
        Ok(wire) => wire
        Err(Observation(code)) | Err(Store(Observation(code))) => return code
        Err(Store(Preparation(Preflight(_)))) => return -35
        Err(Store(Preparation(Codec(CapacityExceeded)))) => return -4
        Err(MissingOriginal) => return -41
        Err(_) => return -32
      }
  }
  record.pending = true
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, @utf8.encode(text)),
  )
  record.pending = false
  if result == 0 {
    record.produced = true
  }
  result
}

///|
// Enter the original request after its source has been observed. This borrow
// stays with the output on every subsequent refusal and cleanup path.
fn begin_sdk_read_request(
  value : Instance,
  record : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  projection : PublicationCommitExportProjection,
  slot : @buffers.BufferSlot,
  physical : Int32,
  handle : Int32,
  observed_at_ms : Int64,
  kind : SDKReadExport,
) -> Result[(String, String), Int32] {
  guard !record.invoked && !record.pending && !record.produced else {
    return Err(-33)
  }
  if record.projection is Some(original) && original != projection {
    return Err(-33)
  }
  record.projection = Some(projection)
  record.invoked = true
  let request = if value.publications.get(record.publication) is None {
    let expected : @local_run.LocalSavedReadOperation = match kind {
      DeliveryStorage => ReadResult
      DeliveryLookup => ObserveDeliveryAttempt
    }
    guard saved_sdk_read_driver(value, record, slot) is Some(driver) else {
      return Err(-30)
    }
    let original = driver.request()
    guard original.operation == expected else { return Err(-30) }
    if kind is DeliveryStorage {
      guard driver.begin_delivery() else { return Err(-33) }
      record.sdk_saved_driver = Some(driver)
    }
    let request = {
      result_name: original.result_name,
      format: original.format,
      attempt_id: original.attempt_id,
      observed_at_ms,
    }
    record.sdk_read_request = Some((slot, request))
    request
  } else {
    guard observed_at_ms == 0L else { return Err(-30) }
    let borrow = match
      @buffers.borrow_filled_payload_input(value.pool, slot, () => {
        physical_reader_stop(physical, handle) == 0
      }) {
      Ok(borrow) => borrow
      Err(issue) => return Err(issue_code(issue))
    }
    record.state_borrow = Some(borrow)
    match admit_sdk_read_request(value, record, borrow.slot) {
      Ok(request) => request
      Err(code) => return Err(code)
    }
  }
  guard request.result_name == context.result_name &&
    request.format == context.format &&
    request.observed_at_ms <= 253402300799999L &&
    sdk_payload_observed_at(request.observed_at_ms) is Some(observed_at) else {
    return Err(-30)
  }
  Ok((request.attempt_id, observed_at))
}

///|
/// The already-admitted Saved source belongs to the Journal Read enclosing
/// this Publication Write. Its reader and current handle must still be lent.
fn saved_delivery_journal_reader(
  value : Instance,
  current : StoredRunConfiguration,
) -> (Int32, Int64)? {
  guard current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(installed) &&
    !installed.closing &&
    !installed.output_closed &&
    installed.publication_read is None &&
    installed.journal_data_read is Some((reader, _, _)) &&
    installed.journal_reader == Some(reader) else {
    return None
  }
  Some((handle, reader))
}

///|
/// Check the current Result authority with the original enclosing Journal
/// Reader still lent. Publication write custody is verified independently.
fn sdk_saved_delivery_writer_context(
  value : Instance,
  first : StoredPublicationCommitExport,
  run : Int32,
  configuration : Int32,
  journal : (Int32, Int64),
) -> Result[OriginalSDKReadContext, Int32] {
  saved_sdk_read_context(
    value,
    first,
    run,
    configuration,
    ContinueDelivery,
    staged_observation=Some((parent, saved, current) => {
      guard saved_delivery_journal_reader(value, current) == Some(journal) &&
        first.sdk_payload_record is Some((payload_handle, _, _)) &&
        saved.reader_payload == Some(payload_handle) &&
        value.payload_records.get(payload_handle) is Some(payload) &&
        !payload.closing &&
        payload.source is SavedResult(actual_parent, actual_saved) &&
        physical_equal(parent, actual_parent) &&
        physical_equal(saved, actual_saved) else {
        return Err(-41)
      }
      saved_result_read_current(
        value,
        parent,
        current,
        saved.request.result_name,
      ).map(_ => true)
    }),
  )
}

///|
/// The physical precommit of the same proposal rechecks current authority
/// after staging. This export cannot construct a proposal.
pub fn validate_publication_sdk_read_delivery_storage(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(first) &&
    first.projection == Some(SDKReadDeliveryStorage(input, run)) &&
    value.copies.get(input) is Some((input_slot, _)) &&
    sdk_read_request_slot(value, first, input_slot) &&
    !first.pending &&
    first.produced &&
    !first.output_closed &&
    sdk_first_delivery(first) is Some(prepared) else {
    return -33
  }
  let (serial, saved_journal) = first.sdk_delivery_write
  guard serial > 0L else { return -41 }
  fn validation_code(
    issue : @local_run.LocalSDKReadDeliveryIssue[Int32],
  ) -> Int32 {
    match issue {
      Observation(code) => code
      _ => -32
    }
  }
  fn validate_applied(context : OriginalSDKReadContext) -> Result[Unit, Int32] {
    staged_sdk_delivery_mutations(value, context.current, handle, serial).bind(staged => {
      prepared
      .validate_first_applied_commit(staged, context.check_current)
      .map_err(validation_code)
    })
  }
  let observed = if saved_journal is Some(journal) {
    first.pending = true
    with_sdk_export_transport_capacity(value, first, 4096L, () => {
      sdk_saved_delivery_writer_context(
        value, first, run, current_configuration, journal,
      ).bind(validate_applied)
    })
  } else if value.publications.get(first.publication) is None {
    first.pending = true
    with_saved_sdk_delivery_body(
      value,
      first,
      first,
      run,
      current_configuration,
      [],
      SelectedDeliveryPayload,
      (context, _) => validate_applied(context),
    )
  } else {
    let context = match
      original_sdk_read_context(value, first, run, current_configuration) {
      Err(code) => return code
      Ok(context) => context
    }
    first.pending = true
    with_sdk_export_transport_capacity(value, first, 4096L, () => {
      validate_applied(context)
    })
  }
  first.pending = false
  match observed {
    Err(code) => code
    Ok(_) => 0
  }
}

///|
/// The original Store supplier reports the disposition of the exact atomic
/// write it already staged and validated. The first holder stays the same.
pub fn observe_publication_sdk_first_commit(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  mode : Int32,
) -> Int32 {
  let outcome : @local_run.LocalSDKFirstDeliveryOutcome = match mode {
    0 => FirstCommitConfirmed
    1 => FirstCommitUnknown
    _ => return -3
  }
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(first) &&
    first.projection == Some(SDKReadDeliveryStorage(input, run)) &&
    value.copies.get(input) is Some((input_slot, _)) &&
    sdk_read_request_slot(value, first, input_slot) &&
    first.produced &&
    first.output_closed &&
    sdk_first_delivery(first) is Some(prepared) else {
    return -33
  }
  if value.closing || value.runtime_closing || first.closing || first.pending {
    return -5
  }
  if prepared.observe_first_commit(outcome) {
    0
  } else {
    -33
  }
}

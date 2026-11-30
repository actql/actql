///|
fn sdk_terminal_issue(
  issue : @local_run.LocalSDKDeliveryTerminalIssue[Int],
) -> Int {
  match issue {
    Current(issue) => sdk_payload_codec_issue(issue)
    Observation(Observation(code))
    | Observation(Store(Observation(code)))
    | Query(code) => code
    Observation(Store(Preparation(Preflight(_)))) => -35
    Observation(MissingOriginal)
    | Observation(MissingAttempt)
    | MissingOriginal
    | UnresolvedOriginal => -41
    Encoding(CapacityExceeded) | CapacityExceeded => -4
    _ => -32
  }
}

///|
fn sdk_terminal_observe(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
) -> Int {
  guard sdk_delivery_terminal(first) is Some(terminal) &&
    retained_sdk_read_request(value, first) is Some(request) else {
    return -33
  }
  let observation = terminal.observe_for_source(
    context.source,
    context.current.account,
    context.finite,
    context.selection,
    context.sdk.adoption_cid,
    context.owner,
    context.view,
    context.result_name,
    context.format,
    request.attempt_id,
    8,
    (table, key) => {
      sdk_run_journal_port(
        value,
        context.current,
        1,
        table,
        key,
        publication=true,
      )
    },
    context.check_current,
  )
  match observation {
    Ok(_) => 0
    Err(issue) => sdk_terminal_issue(issue)
  }
}

///|
/// Observe actual same-Store terminal evidence only. This call does not write,
/// retry, read payload, issue a candidate or change original Run state.
pub fn observe_publication_sdk_terminal(
  nonce : Int64,
  first_handle : Int,
  current_configuration : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) else {
    return -2
  }
  if first.pending {
    return -5
  }
  let context = match
    original_sdk_read_context(
      value,
      first,
      run,
      current_configuration,
      saved_use=ReconcileDelivery,
    ) {
    Ok(context) => context
    Err(code) => return code
  }
  let source = sdk_payload_record_current(
    value, first, context, current_configuration,
  )
  if source != 0 {
    return source
  }
  let code = sdk_terminal_observe(value, first, context)
  if code != 0 {
    return code
  }
  sdk_payload_finish_current(value, first, context, current_configuration)
}

///|
/// Observe the exact Result and delivery rows on the current terminal frame.
/// Saved uses the Common ordered batch with its original Run and index guards.
fn[T] with_sdk_terminal_read(
  value : Instance,
  output : StoredPublicationCommitExport,
  first : StoredPublicationCommitExport,
  run : Int,
  configuration : Int,
  targets : Array[(String, String, Int)],
  encoding : @local_run.LocalSDKPayloadEncoding,
  consume : (
    OriginalSDKReadContext,
    (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
  ) -> Result[T, Int],
) -> Result[T, Int] {
  if value.publications.get(first.publication) is None {
    return with_saved_sdk_delivery_body(
      value,
      output,
      first,
      run,
      configuration,
      targets,
      TerminalDeliveryWrite(encoding),
      consume,
      mode=BeforeDeliveryWrite,
    )
  }
  let context = match
    original_sdk_read_context(value, first, run, configuration) {
    Ok(context) => context
    Err(code) => return Err(code)
  }
  let current = sdk_payload_record_current(value, first, context, configuration)
  if current != 0 {
    return Err(current)
  }
  with_sdk_ordered_body_bundle(
    value,
    output,
    context,
    targets,
    read => consume(context, read),
    oversized_code=_ => -32,
    mode=BeforeDeliveryWrite,
  )
}

///|
fn sdk_terminal_finish_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  configuration : Int,
) -> Int {
  if context.closed_saved_read {
    // The Host still checks that same Reader at export return and before the
    // physical COMMIT. The other transaction must admit its own observation.
    match (context.check_current)() {
      Ok(_) => 0
      Err(code) => code
    }
  } else {
    sdk_payload_finish_current(value, first, context, configuration)
  }
}

///|
/// Propose the original terminal CAS rows before physical COMMIT. Cached
/// revalidation after those writes checks the retained successor inside that
/// transaction; it remains precommit validation, never a durable ACK.
pub fn produce_publication_sdk_terminal_storage(
  nonce : Int64,
  handle : Int,
  first_handle : Int,
  observed_at_ms : Int64,
  current_configuration : Int,
  mode : Int,
) -> Int {
  if mode != 0 && mode != 1 {
    return -3
  }
  let cancelled = mode == 1
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    sdk_delivery_encoding(first) is Some(encoding) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) else {
    return -2
  }
  if output.publication != first.publication || handle == first_handle {
    return -3
  }
  if output.pending || output.closing || output.output_closed {
    return -5
  }
  let projection = SDKTerminalStorage(first_handle, cancelled, Staged)
  if output.projection is Some(original) && original != projection {
    return -33
  }
  if output.produced {
    output.pending = true
    let current = sdk_terminal_validate_applied(
      value, output, first, run, current_configuration, handle,
    )
    output.pending = false
    if current == 0 {
      output.projection = Some(
        SDKTerminalStorage(first_handle, cancelled, Validated),
      )
    }
    return current
  }
  let code = sdk_terminal_prepare_output(
    value, output, first, run, encoding, observed_at_ms, cancelled, current_configuration,
    first_handle, handle,
  )
  output.pending = false
  code
}

///|
fn sdk_terminal_validate_applied(
  value : Instance,
  output : StoredPublicationCommitExport,
  first : StoredPublicationCommitExport,
  run : Int,
  configuration : Int,
  holder : Int,
) -> Int {
  let (serial, journal) = output.sdk_delivery_write
  guard serial > 0L &&
    sdk_delivery_terminal(first) is Some(terminal) &&
    retained_sdk_read_request(value, first) is Some(request) else {
    return -41
  }
  let check = with_sdk_export_transport_capacity(value, output, 4096L, () => {
    let context = if value.publications.get(first.publication) is None {
      guard journal is Some(original) else { return Err(-41) }
      sdk_saved_delivery_writer_context(
        value, first, run, configuration, original,
      )
    } else {
      original_sdk_read_context(value, first, run, configuration).bind(current => {
        let code = sdk_payload_record_current(
          value, first, current, configuration,
        )
        if code == 0 {
          Ok(current)
        } else {
          Err(code)
        }
      })
    }
    context.bind(observed => {
      staged_sdk_delivery_mutations(value, observed.current, holder, serial)
      .bind(staged => {
        terminal
        .validate_applied_for_source(
          observed.source,
          observed.current.account,
          observed.finite,
          observed.selection,
          observed.sdk.adoption_cid,
          observed.owner,
          observed.view,
          observed.result_name,
          observed.format,
          request.attempt_id,
          8,
          staged,
          observed.check_current,
        )
        .map_err(sdk_terminal_issue)
      })
      .bind(_ => {
        let code = sdk_terminal_finish_current(
          value, first, observed, configuration,
        )
        if code == 0 {
          Ok(())
        } else {
          Err(code)
        }
      })
    })
  })
  match check {
    Ok(_) => 0
    Err(code) => code
  }
}

///|
/// A trusted physical supplier calls this only after its exact terminal
/// transaction returned COMMIT. The existing precommit observation already
/// validated the same record, head and receipt when applicable.
pub fn confirm_publication_sdk_terminal_commit(
  nonce : Int64,
  handle : Int,
  first_handle : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.commit_exports.get(first_handle) is Some(first) else {
    return -2
  }
  guard handle != first_handle &&
    output.publication == first.publication &&
    output.sdk_payload_parent == Some(first_handle) &&
    first.projection is Some(SDKReadDeliveryStorage(_, _)) &&
    sdk_delivery_terminal(first) is Some(_) &&
    output.projection is Some(SDKTerminalStorage(parent, cancelled, Validated)) &&
    parent == first_handle else {
    return -33
  }
  if !output.produced ||
    output.pending ||
    output.closing ||
    output.output_closed ||
    first.pending ||
    first.closing {
    return -5
  }
  output.projection = Some(
    SDKTerminalStorage(first_handle, cancelled, Committed),
  )
  0
}

///|
fn sdk_terminal_prepare_output(
  value : Instance,
  output : StoredPublicationCommitExport,
  first : StoredPublicationCommitExport,
  run : Int,
  encoding : @local_run.LocalSDKPayloadEncoding,
  observed_at_ms : Int64,
  cancelled : Bool,
  configuration : Int,
  first_handle : Int,
  output_handle : Int,
) -> Int {
  let targets = match sdk_first_delivery(first) {
    Some(prepared) => @local_run.sdk_read_delivery_phase_rows(prepared)
    None => []
  }
  let prepare = (context : OriginalSDKReadContext, read) => {
    if output.invoked {
      return Err(-33)
    }
    output.pending = true
    output.invoked = true
    output.projection = Some(
      SDKTerminalStorage(first_handle, cancelled, Staged),
    )
    output.sdk_payload_parent = Some(first_handle)
    guard retained_sdk_read_request(value, first) is Some(request) &&
      sdk_payload_observed_at(observed_at_ms) is Some(at) &&
      sdk_first_delivery(first) is Some(_) else {
      return Err(-30)
    }
    let attempt_id = request.attempt_id
    let observed_head : Ref[@host.ClientJournalPhysicalRow?] = Ref(None)
    let observe = (table, key) => {
      let actual = read(table, key)
      if context.closed_saved_read &&
        table == @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE &&
        actual is Ok(Some(row)) {
        observed_head.val = Some(row)
      }
      actual
    }
    encoding
    .prepare_terminal_for_source(
      context.source,
      context.current.account,
      context.finite,
      context.selection,
      context.sdk.adoption_cid,
      context.owner,
      context.view,
      context.result_name,
      context.format,
      attempt_id,
      at,
      8,
      observe,
      context.check_current,
      cancelled~,
    )
    .map(terminal => {
      // Confirm exact bytes here while the first transfer's capacity is held.
      // The following batch still reads every independently selected new key.
      let expected = terminal.original_streaming_head_row()
      let checked = observed_head.val is Some(row) &&
        row.key == expected.key &&
        row.revision == expected.revision &&
        row.body == expected.body
      (context, terminal, checked)
    })
    .map_err(sdk_terminal_issue)
  }
  // Observe the original Run, index, payload and active delivery before
  // issuing any mutation in this writer frame.
  let (context, terminal, head_checked) = match
    with_sdk_terminal_read(
      value, output, first, run, configuration, targets, encoding, prepare,
    ) {
    Ok(prepared) => prepared
    Err(code) => return code
  }
  if first.sdk_saved_driver is Some(driver) {
    guard driver.retain_prepared_terminal(terminal) else { return -33 }
  } else {
    first.sdk_payload_terminal = Some(terminal)
  }
  let targets = terminal.storage_targets()
  let reuse_head = context.closed_saved_read
  if reuse_head {
    guard head_checked &&
      targets.pop() is Some((table, key, _)) &&
      table == @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE &&
      key == terminal.original_streaming_head_row().key else {
      return -41
    }
  }
  let rows = match
    with_sdk_ordered_body_bundle(
      value,
      output,
      context,
      targets,
      read => {
        terminal
        .storage_mutations_from_store(
          (table, key) => {
            if reuse_head &&
              table == @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE {
              let head = terminal.original_streaming_head_row()
              if key != head.key {
                return Err(-41)
              }
              Ok(Some(head))
            } else {
              read(table, key)
            }
          },
          context.check_current,
        )
        .map_err(sdk_terminal_issue)
      },
      oversized_code=ordinal => {
        if !reuse_head && ordinal == targets.length() - 1 {
          -32
        } else {
          -41
        }
      },
      mode=BeforeDeliveryWrite,
    ) {
    Ok(packet) => packet
    Err(code) => return code
  }
  let journal = if value.publications.get(first.publication) is None {
    guard saved_delivery_journal_reader(value, context.current)
      is Some(original) else {
      return -41
    }
    Some(original)
  } else {
    None
  }
  match
    offer_sdk_delivery_mutations(
      value,
      output,
      context.current,
      output_handle,
      rows,
      rows.length() - 1,
    ) {
    Err(code) => code
    Ok(serial) if serial > 0L => {
      output.sdk_delivery_write = (serial, journal)
      output.produced = true
      output.pending = false
      sdk_terminal_finish_current(value, first, context, configuration)
    }
    Ok(_) => -41
  }
}

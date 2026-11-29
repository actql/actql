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
  staged_read? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
) -> Int {
  guard first.sdk_payload_terminal is Some(terminal) &&
    first.state_borrow is Some(input) &&
    sdk_read_request_fields(value, input.slot) is Some(request) &&
    required_text(request, "attempt_id") is Some(attempt_id) else {
    return -33
  }
  let observation = if staged_read is Some(read) {
    terminal.validate_staged_successor_for_source(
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
      8,
      read,
      context.check_current,
    )
  } else {
    terminal.observe_for_source(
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
      8,
      (table, key) => {
        sdk_run_journal_port(value, context.current, 1, table, key)
      },
      context.check_current,
    )
  }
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
/// Observe the original Sealed record, its allocation, and the delivery rows
/// on the same non-interruptible Reader. The original binding consumes the
/// first rows before Common can see a delivery row.
fn[T] with_bound_sdk_terminal_read(
  value : Instance,
  output : StoredPublicationCommitExport,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  configuration : Int,
  targets : Array[(String, String, Int)],
  consume : ((String, String) -> Result[@host.ClientJournalPhysicalRow?, Int]) -> Result[
    T,
    Int,
  ],
) -> Result[T, Int] {
  let payload_rows = if context.closed_saved_read &&
    first.sdk_payload_record is Some((handle, _, _)) &&
    value.payload_records.get(handle) is Some(payload) {
    sdk_saved_payload_rows(payload)
  } else {
    []
  }
  if payload_rows.is_empty() {
    let current = sdk_payload_record_current(
      value, first, context, configuration,
    )
    if current != 0 {
      return Err(current)
    }
  }
  let expected = payload_rows.copy()
  for target in targets {
    expected.push(target)
  }
  with_sdk_ordered_body_bundle(
    value,
    output,
    context,
    expected,
    read => {
      if !payload_rows.is_empty() {
        let current = sdk_payload_record_current(
          value,
          first,
          context,
          configuration,
          read_sealed=Some(read),
        )
        if current != 0 {
          return Err(current)
        }
      }
      consume(read)
    },
    oversized_code=ordinal => {
      if ordinal < payload_rows.length() {
        -41
      } else {
        -32
      }
    },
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
    first.sdk_payload_outcome is Some(Ok(encoding)) &&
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
  let context = match
    original_sdk_read_context(
      value,
      first,
      run,
      current_configuration,
      closed_read_phase=true,
    ) {
    Ok(context) => context
    Err(code) => return code
  }
  if output.produced {
    let targets = match first.sdk_payload_terminal {
      Some(terminal) => terminal.staged_successor_targets()
      None => []
    }
    let staged = with_bound_sdk_terminal_read(
      value,
      output,
      first,
      context,
      current_configuration,
      targets,
      read => {
        guard first.sdk_payload_terminal is Some(_) else { return Err(-33) }
        output.pending = true
        let observed = sdk_terminal_observe(
          value,
          first,
          context,
          staged_read=Some(read),
        )
        if observed == 0 {
          Ok(())
        } else {
          Err(observed)
        }
      },
    )
    let current = match staged {
      Ok(_) =>
        sdk_terminal_finish_current(
          value, first, context, current_configuration,
        )
      Err(code) => code
    }
    output.pending = false
    if current == 0 {
      output.projection = Some(
        SDKTerminalStorage(first_handle, cancelled, Validated),
      )
    }
    return current
  }
  let code = sdk_terminal_prepare_output(
    value, output, first, context, encoding, observed_at_ms, cancelled, current_configuration,
    first_handle,
  )
  output.pending = false
  if code != 0 {
    return code
  }
  sdk_terminal_finish_current(value, first, context, current_configuration)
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
    first.sdk_payload_terminal is Some(_) &&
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
  context : OriginalSDKReadContext,
  encoding : @local_run.LocalSDKPayloadEncoding,
  observed_at_ms : Int64,
  cancelled : Bool,
  configuration : Int,
  first_handle : Int,
) -> Int {
  let targets = match first.sdk_delivery_first {
    Some(prepared) => @local_run.sdk_read_delivery_phase_rows(prepared)
    None => []
  }
  let terminal = match
    with_bound_sdk_terminal_read(
      value,
      output,
      first,
      context,
      configuration,
      targets,
      read => {
        if output.invoked {
          return Err(-33)
        }
        output.pending = true
        output.invoked = true
        output.projection = Some(
          SDKTerminalStorage(first_handle, cancelled, Staged),
        )
        output.sdk_payload_parent = Some(first_handle)
        guard first.state_borrow is Some(original_input) &&
          sdk_read_request_fields(value, original_input.slot) is Some(request) &&
          required_text(request, "attempt_id") is Some(attempt_id) &&
          sdk_payload_observed_at(observed_at_ms) is Some(at) &&
          first.sdk_delivery_first is Some(_) else {
          return Err(-30)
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
          read,
          context.check_current,
          cancelled~,
        )
        .map_err(sdk_terminal_issue)
      },
    ) {
    Ok(terminal) => terminal
    Err(code) => return code
  }
  first.sdk_payload_terminal = Some(terminal)
  let targets = terminal.storage_targets()
  let packet = match
    with_sdk_ordered_body_bundle(
      value,
      output,
      context,
      targets,
      read => {
        terminal
        .storage_from_store(read, context.check_current)
        .map_err(sdk_terminal_issue)
      },
      oversized_code=ordinal => {
        if ordinal == targets.length() - 1 {
          -32
        } else {
          -41
        }
      },
    ) {
    Ok(packet) => packet
    Err(code) => return code
  }
  let code = status(
    @buffers.supply_buffer_output(value.pool, output.slot, @utf8.encode(packet)),
  )
  if code == 0 {
    output.produced = true
  }
  code
}

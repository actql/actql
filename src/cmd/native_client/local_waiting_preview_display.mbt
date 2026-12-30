///|
// This selector consumes the existing saved State, never issues one.
fn local_waiting_effect_checkpoint(wire : String) -> (String, String)? {
  try {
    let state = local_run_display_object(local_input_cursor(wire))
    if local_run_display_text(local_run_display_field(state, "status")) !=
      "waiting_checkpoint" {
      return None
    }
    let checkpoint = local_run_display_object(
      local_run_display_field(state, "checkpoint"),
    )
    if local_run_display_text(local_run_display_field(checkpoint, "kind")) !=
      "effect_set" {
      return None
    }
    Some(
      (
        local_run_display_text(
          local_run_display_field(checkpoint, "checkpoint_id"),
        ),
        local_run_display_text(
          local_run_display_field(checkpoint, "checkpoint_cid"),
        ),
      ),
    )
  } catch {
    ClientStop(_) => None
  }
}

///|
fn local_preview_field(
  value : @canonical.CanonicalValue,
  name : String,
) -> @canonical.CanonicalValue raise ClientStop {
  @canonical.object_field(value, name).unwrap_or_else(() => {
    stop("LocalEffectReviewDisplayUnavailable")
  })
}

///|
let local_waiting_preview_max_bytes : Int32 = 65536

///|
priv struct LocalWaitingPreviewText {
  buffer : StringBuilder
  maximum : Int64
  mut bytes : Int64
}

///|
fn LocalWaitingPreviewText::append(
  self : LocalWaitingPreviewText,
  text : String,
) -> Unit {
  self.bytes += @utf8.encode(text).length().to_int64()
  if self.bytes <= self.maximum {
    self.buffer.write_string(text)
  }
}

///|
fn LocalWaitingPreviewText::append_field(
  self : LocalWaitingPreviewText,
  value : @canonical.CanonicalValue,
  name : String,
) -> Unit raise ClientStop {
  let field = local_preview_field(value, name)
  let policy = @run_host.client_standard_effect_computation_limits()
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  let available = (self.maximum - self.bytes).max(0L).to_int()
  if available > 0 {
    try {
      let (literal, bytes, _, _) = @canonical.stringify_value_with_usage(
        field, available, max_nodes, max_depth,
      )
      self.bytes += bytes.to_int64()
      self.buffer.write_string(literal)
      return
    } catch {
      @encode.OutputLimit => ()
      _ => stop("LocalEffectReviewDisplayUnavailable")
    }
  }
  // Once the presentation will not fit, measure without retaining a literal.
  // The same encoder still checks the admitted value completely.
  let bytes = @canonical.measure_value(field, 2147483647, max_nodes, max_depth) catch {
    _ => stop("LocalEffectReviewDisplayUnavailable")
  }
  self.bytes += bytes.to_int64()
}

///|
// Whitelist displayed evidence. The authenticated Preview enters from the
// existing saved reader. If the display cannot fit, discard it in full and
// leave only the same waiting State and instructions for a full review.
fn local_waiting_preview_display(
  state : String,
  root : @canonical.CanonicalValue,
  maximum : Int32,
) -> String raise ClientStop {
  guard maximum >= 0 &&
    maximum <= local_waiting_preview_max_bytes &&
    local_waiting_effect_checkpoint(state) is Some(_) &&
    local_run_state_display(state) is Some(base) &&
    local_preview_field(root, "effects") is @canonical.Array(effects) else {
    stop("LocalEffectReviewDisplayUnavailable")
  }
  let output : LocalWaitingPreviewText = {
    buffer: StringBuilder(),
    maximum: maximum.to_int64(),
    bytes: 0L,
  }
  output.append(base)
  output.append("Stored Effect Preview (read-only; not approval):\n")
  for effect in @canonical.array_values(effects) {
    output.append("  Effect: ")
    output.append_field(effect, "effect_kind")
    output.append("  Target: ")
    output.append_field(effect, "target")
    output.append("\n  Items: ")
    output.append_field(effect, "count")
    output.append("\n  Preview strength: ")
    output.append_field(effect, "preview_strength")
    output.append("\n  Changes:\n")
    guard local_preview_field(effect, "changes") is @canonical.Array(rows) else {
      stop("LocalEffectReviewDisplayUnavailable")
    }
    for row in @canonical.array_values(rows) {
      output.append("    Row: ")
      output.append_field(row, "target_row_identity")
      output.append("\n      Before: ")
      output.append_field(row, "before")
      output.append("\n      After: ")
      output.append_field(row, "after")
      output.append("\n")
    }
  }
  if output.bytes <= output.maximum {
    output.buffer.to_string()
  } else {
    base +
    "Stored Effect Preview requires \{output.bytes} bytes (display limit \{maximum}). No changes are shown.\n" +
    "Read the complete saved review with an authorized reviewer using reviewCheckpoint with the Original CID above and a sufficient maxBytes.\n" +
    "Approve only after inspecting the complete review for that CID.\n"
  }
}

///|
// The human waiting status borrows the saved Preview for display.
fn LocalCommandPreparationOriginal::restore_waiting_effect_preview(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  run_file : String,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.journal is Some(actual) &&
    physical_equal(actual, capture) &&
    self.run_observation is Some(observation) &&
    observation.saved_effect_review is None &&
    self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.runtime is Some(runtime) &&
    self.saved_observation_business_disjoint() &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed else {
    stop("LocalCheckpointReadUnavailable")
  }
  let settings = configuration.settings
  local_host_result(
    capture.bind_packaged_runtime_in_original_read(
      runtime,
      settings.principal,
      settings.connection,
      configuration.environment_name,
      run_file,
      "runtime.json",
    ),
  )
  |> ignore
  let managed = local_host_result(capture.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  let sqlite = host
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCheckpointReadUnavailable"))
  let store = self.open_run_observation_store(sqlite, managed, installation)
  local_host_result(
    capture.restore_saved_effect_review_in_original_read(
      store,
      selected,
      settings.principal,
      settings.connection,
      installation.namespace_id,
      () => @env.now().to_double(),
      @local_host.AdoptedLocalCheckpointAnswer,
      review => observation.saved_effect_review = Some(review),
    ),
  )
  |> ignore
}

///|
// status opens only the original Store and retains its reader before any
// fallible restoration. The normal command cleanup retires every read alias.
fn LocalCommandPreparationOriginal::display_saved_waiting_run(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  wire : String,
) -> String raise ClientStop {
  guard local_waiting_effect_checkpoint(wire) is Some((id, cid)) else {
    return local_run_state_display(wire).unwrap_or_else(() => {
      stop("LocalRunStateDisplayUnavailable")
    })
  }
  let settings = configuration.settings
  let selected = match
    local_host_result(
      capture.lookup_original_checkpoint_by_id_in_original_read(
        settings.principal,
        settings.connection,
        id,
        @env.now().to_double(),
      ),
    ) {
    Ok(Some(value)) if value.checkpoint_cid() == cid => value
    _ => stop("LocalOriginalCheckpointUnavailable")
  }
  guard self.run_observation is Some(existing) else {
    stop("LocalEffectReviewDisplayUnavailable")
  }
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  let installation = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  if existing.saved_effect_review is None {
    self.restore_waiting_effect_preview(
      capture, configuration, selected, run_file, installation,
    )
  }
  guard existing.saved_effect_review is Some(reader) else {
    stop("LocalEffectReviewDisplayUnavailable")
  }
  let policy = @run_host.client_standard_effect_computation_limits()
  let preview = local_host_result(
    reader.display_preview_in_original_read(
      @env.now().to_double(),
      {
        max_wire_bytes: native_mock_effect_record_bytes(installation),
        max_nodes: policy.effects.max_admission_nodes,
        max_depth: policy.effects.max_admission_depth,
      },
      id,
      cid,
    ),
  )
  local_waiting_preview_display(wire, preview, local_waiting_preview_max_bytes)
}

///|
// Fresh run reuses this command's persisted Preview and waiting record.
fn LocalCommandPreparationOriginal::prepare_human_run_reply(
  self : Self,
  settings : LocalHostSettings,
  wire : String,
) -> String raise ClientStop {
  guard local_waiting_effect_checkpoint(wire) is Some((id, cid)) else {
    self.run_reply = Some(RunHuman)
    return wire
  }
  guard self.business is Some(business) &&
    self.journal is Some(capture) &&
    business.effect_model is Some(state) &&
    state.source_start is Some(first) &&
    state.source_review is Some(saved) else {
    stop("LocalEffectReviewDisplayUnavailable")
  }
  let preview = local_host_result(
    saved.display_preview_in_original_read(
      capture,
      first,
      state.first.definition,
      settings.principal,
      () => !self.closing && !self.closed && !business.request_retiring,
      settings.connection,
      id,
      cid,
    ),
  )
  let response = local_waiting_preview_display(
    wire, preview, local_waiting_preview_max_bytes,
  )
  self.run_reply = Some(RunRenderedHuman)
  response
}

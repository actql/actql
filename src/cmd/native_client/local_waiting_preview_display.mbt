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
fn local_preview_literal(
  value : @canonical.CanonicalValue,
) -> String raise ClientStop {
  @canonical.stringify_value(value, 65536, 8192, 64) catch {
    _ => stop("LocalEffectReviewDisplayUnavailable")
  }
}

///|
// Whitelist displayed evidence, never print the private continuation, guard,
// request/credential handles or authoring evidence. Canonical JSON literals
// preserve precision and escape terminal control characters in original DATA.
fn local_waiting_preview_display(
  state : String,
  root : @canonical.CanonicalValue,
  maximum~ : Int32 = 65536,
) -> String? {
  if maximum < 0 ||
    maximum > 65536 ||
    local_waiting_effect_checkpoint(state) is None {
    return None
  }
  try {
    guard local_preview_field(root, "effects") is @canonical.Array(effects) else {
      return None
    }
    let output : LocalRunStateText = {
      buffer: StringBuilder(),
      remaining_bytes: maximum,
    }
    output.append(
      local_run_state_display(state).unwrap_or_else(() => {
        stop("LocalRunStateDisplayUnavailable")
      }),
    )
    output.append("Stored Effect Preview (read-only; not approval):\n")
    for effect in @canonical.array_values(effects) {
      output.append(
        "  Effect: " +
        local_preview_literal(local_preview_field(effect, "effect_kind")) +
        "  Target: " +
        local_preview_literal(local_preview_field(effect, "target")) +
        "\n  Items: " +
        local_preview_literal(local_preview_field(effect, "count")) +
        "\n  Preview strength: " +
        local_preview_literal(local_preview_field(effect, "preview_strength")) +
        "\n  Changes:\n",
      )
      guard local_preview_field(effect, "changes") is @canonical.Array(rows) else {
        return None
      }
      for row in @canonical.array_values(rows) {
        output.append(
          "    Row: " +
          local_preview_literal(local_preview_field(row, "target_row_identity")) +
          "\n      Before: " +
          local_preview_literal(local_preview_field(row, "before")) +
          "\n      After: " +
          local_preview_literal(local_preview_field(row, "after")) +
          "\n",
        )
      }
    }
    Some(output.buffer.to_string())
  } catch {
    ClientStop(_) => None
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
  native_timing_begin(38)
  defer native_timing_end(38)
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
  let base = local_run_state_display(wire).unwrap_or_else(() => {
    stop("LocalRunStateDisplayUnavailable")
  })
  guard local_waiting_effect_checkpoint(wire) is Some((id, cid)) else {
    return base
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
  local_waiting_preview_display(wire, preview).unwrap_or_else(() => {
    stop("LocalEffectReviewDisplayUnavailable")
  })
}

///|
// Fresh run reuses this command's persisted Preview and waiting record.
fn LocalCommandPreparationOriginal::display_fresh_waiting_run(
  self : Self,
  settings : LocalHostSettings,
  wire : String,
) -> String raise ClientStop {
  let base = local_run_state_display(wire).unwrap_or_else(() => {
    "Local run response (original Submission preserved):\n" + wire
  })
  guard local_waiting_effect_checkpoint(wire) is Some((id, cid)) else {
    return base
  }
  guard self.business is Some(business) else {
    stop("LocalEffectReviewDisplayUnavailable")
  }
  let preview = if business.model_work.length() == 1 {
    local_host_result(
      business.model_work[0].display_preview_in_original_read(
        settings.connection,
        id,
        cid,
      ),
    )
  } else {
    guard business.model_work.is_empty() &&
      self.journal is Some(capture) &&
      business.effect_model is Some(state) &&
      state.source_start is Some(first) &&
      state.source_review is Some(saved) else {
      stop("LocalEffectReviewDisplayUnavailable")
    }
    local_host_result(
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
  }
  local_waiting_preview_display(wire, preview).unwrap_or_else(() => {
    stop("LocalEffectReviewDisplayUnavailable")
  })
}

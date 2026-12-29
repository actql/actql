///|
fn[T] Result::require_model_effect_source_identity(
  self : Result[T, NativeLocalEffectSourceIdentityIssue],
) -> T raise NativeLocalFileEffectModelIssue {
  match self {
    Ok(value) => value
    Err(issue) => raise NativeLocalFileEffectModelIssue::SourceIdentity(issue)
  }
}

///|
// This record H1/R8/W3; the returned construction tuple also borrows the
// SAME installed Plan (one additional reference). Eight arrays for retained evidence, capture/original
// projections, root inventory and a quote-input/receiver-read vector reused
// across nonoverlapping phases; optional consumer/scan/result frames.
// The source Unit inventory adds one Array and one reference in this holder.
// Root/provider/port controls use the existing composed-root quote before
// their constructors. Per producer metadata: restricted read H1/R4/W1, narrowing closure H1/R2/W1,
// and the supplied-input enum H1/R1. The remaining-work input-limits copy
// adds H1/R1/W2 and its existing input-constructor closure retains one work Word. No Source bytes are copied; the original
// physical captures keep their own backing and lifetime. The fixed prefix
// view adds one GeneratedSequence H1/R22, Some(last) H1/W1, two returned/lookup
// Some frames H2/R2 and a fixed one-reference retained-id Array H2/R11/W2.
fn model_effect_read_controls(count : Int32) -> Int64? {
  guard @execution.preparation_array_representation(1L, count.to_int64(), true)
    is Some(array) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: 14L + 3L * count.to_int64() + 9L * array.record_headers,
    reference_slots: 53L + 7L * count.to_int64() + 9L * array.reference_slots,
    scalar_words: 12L + 2L * count.to_int64() + 9L * array.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn model_effect_initial_read_extent(
  limits : @infer.Limits,
  source_count : Int32,
) -> (Int64, Int64)? {
  guard model_effect_read_controls(source_count) is Some(controls) &&
    @execution.checked_preparation_add_product(
      limits.mapping.logical.max_live_value_bytes,
      controls,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      limits.identity.wire.max_bytes.to_int64(),
      controls,
      1L,
    )
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
fn NativeLocalEffectModelRead::grow(
  self : Self,
  work : NativeLocalFileEffectWork,
  retained : Int64,
  execution : Int64,
) -> Unit raise NativeLocalFileEffectModelIssue {
  let r = Int64::max(self.retained, retained)
  let e = Int64::max(self.execution, execution)
  guard self.consumer is Some(consumer) else {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  }
  if r > self.retained || e > self.execution {
    @host.grow_client_model_read_preparing_capacity(
      self.read,
      consumer,
      work.first.model_compiled.unwrap(),
      work.first.definition,
      work.model_graph(),
      r,
      e,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
    .require_model_effect_source_identity()
    self.retained = r
    self.execution = e
  }
  // Pure original caller identity after a grow callback, including covered
  // steps. A reentrant cleanup cannot replace or retire this construction.
  guard work.model_read is Some(same) && physical_equal(same, self) else {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  }
}

///|
// Measure the retained physical capture in the Model's original Read. The
// caller still owns the checked source selection and its evidence issuer.
fn NativeLocalFileEffectWork::identify_model_effect_capture(
  self : Self,
  held : NativeLocalEffectModelRead,
  source : @execution_query.CapturedInputSource,
  index : Int32,
) -> @execution_query.CapturedSourceRelationIdentity raise NativeLocalFileEffectModelIssue {
  let limits = self.first._retained_models[0]._retained_limits
  guard held.scan is None else {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  }
  let controls = model_effect_read_controls(index + 1).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  // Reuse the closed-protocol construction quote. The existing logical codec
  // is bounded by 4096 bytes and the Source observation codec by 16384. Two
  // original evidence outputs, plus their array/projection controls, coexist
  // with the source identity scan; reserve before any of those constructors.
  let metadata = @host.client_protocol_metadata_construction_bytes(
      16384,
      2L,
      copies=2,
      extra_controls=controls,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    }).0
  let basis_r = @execution.checked_preparation_add_product(
    held.retained,
    metadata,
    1L,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  let basis_e = @execution.checked_preparation_add_product(
    held.execution,
    metadata,
    1L,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  let grow_scan = (capacity : @execution.ExecutionCapacity) => {
    let r = @execution.checked_preparation_add_product(
      basis_r,
      @execution.execution_capacity_retained_bytes(capacity),
      1L,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    })
    let e = @execution.checked_preparation_add_product(
      basis_e,
      @execution.execution_capacity_execution_bytes(capacity),
      1L,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    })
    held.grow(self, r, e)
  }
  let start = @execution_query.captured_source_cell_identity_start_capacity(
    source,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  grow_scan(start)
  let scan = @execution_query.start_captured_source_cell_identity(
      source,
      limits.identity.rows,
      limits.output_values,
      limits.identity.wire,
      limits.identity.logical_wire,
      limits.identity.schema,
      limits.identity.work,
      limits.identity.workspace,
      16777216,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Capture(issue))
    .require_model_effect_source_identity()
  held.scan = Some(scan)
  let driven = @execution_query.drive_captured_source_cell_identity(
    scan,
    next => {
      grow_scan(next) catch {
        issue => return Err(issue)
      }
      Ok(())
    },
    () => {
      NativeLocalFileEffectModelIssue::Input(
        "LocalOriginalModelSourceIdentityUnavailable",
      )
    },
    issue => NativeLocalFileEffectModelIssue::SourceIdentity(Capture(issue)),
  )
  match driven {
    Err(issue) => raise issue
    Ok(_) => ()
  }
  let identity = @execution_query.finish_captured_source_cell_identity(scan)
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Capture(issue))
    .require_model_effect_source_identity()
  held.scan = None
  identity
}

///|
// Retain the same checked acquisition and completed reader receipt in the
// Model's original Read. Whole and Query differ only in their evidence codec.
fn NativeLocalFileEffectWork::prepare_model_effect_row_source(
  self : Self,
  held : NativeLocalEffectModelRead,
  graph : @strategy.CheckedDAG,
  source : @execution_query.CapturedInputSource,
  captured : @rows.RowSourceCapture,
  original : NativeLocalFileEffectSourceOriginal,
  index : Int32,
  task : Int32,
  authority : String,
  observed_at : String,
) -> Unit raise NativeLocalFileEffectModelIssue {
  let identity = self.identify_model_effect_capture(held, source, index)
  held.identities.push(identity)
  let logical = (match original {
      WholeEffectInput(acquisition, _) =>
        @host.issue_captured_whole_source_input_logical(
          graph,
          source,
          identity,
          acquisition,
          task~,
        )
      QueryEffectInput(acquisition, _) =>
        @host.issue_captured_source_input_logical(
          graph,
          source,
          identity,
          @rows.row_acquisition_requirement(acquisition),
          task~,
        )
    })
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Logical(issue))
    .require_model_effect_source_identity()
  held.logicals.push(logical)
  let observation = (match original {
      WholeEffectInput(_, acquisition) => {
        let facts = @rows.row_input_acquisition_facts(acquisition)
        @rows.issue_row_input_source_evidence(
          acquisition,
          captured,
          identity,
          logical,
          authority,
          facts.source_data_policy_cid,
          observed_at,
        )
      }
      QueryEffectInput(acquisition, _) => {
        let requirement = @rows.row_acquisition_requirement(acquisition)
        guard @planning.query_requirement_source_evidence_facts(requirement)
          is Some(facts) else {
          refuse_model_effect_input(
            "LocalOriginalModelSourceEvidenceUnavailable",
          )
        }
        @rows.issue_row_source_evidence(
          acquisition,
          captured,
          identity,
          logical,
          authority,
          facts.source_data_policy_cid,
          observed_at,
        )
      }
    })
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Observation(issue))
    .require_model_effect_source_identity()
  held.observations.push(observation)
}

///|
// The Model's existing Read retains the sealed Source alongside its other
// admitted evidence. It stays charged through the source-Unit handoff.
fn NativeLocalEffectModelRead::retain_source_metadata(
  self : Self,
  work : NativeLocalFileEffectWork,
) -> Unit raise NativeLocalFileEffectModelIssue {
  let wire = work.first._retained_models[0]._retained_limits.identity.wire
  guard @host.client_invocation_source_metadata_growth(
      self.observations,
      wire.max_bytes,
      wire.max_nodes,
    )
    is Some(additional) &&
    @execution.checked_preparation_add_product(self.retained, additional, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(self.execution, additional, 1L)
    is Some(execution) else {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  }
  self.grow(work, retained, execution)
  self.retained_source_metadata = additional
}

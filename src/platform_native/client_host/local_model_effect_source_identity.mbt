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
// This record H1/R7/W3; the returned construction tuple also borrows the
// SAME installed Plan (one additional reference). eight arrays for retained evidence, capture/original
// projections, root inventory and a quote-input/receiver-read vector reused
// across nonoverlapping phases; optional consumer/scan/result frames.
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
    record_headers: 14L + 3L * count.to_int64() + 8L * array.record_headers,
    reference_slots: 52L + 7L * count.to_int64() + 8L * array.reference_slots,
    scalar_words: 11L + 2L * count.to_int64() + 8L * array.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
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
// Only the exact no-keyed checked graph enters this branch. The existing
// Source/Row issuers admit the original whole-input tuples; no request,
// synthetic ContentRef, provider observation or received rows are invented.
fn NativeLocalFileEffectWork::prepare_model_effect_whole_source(
  self : Self,
  held : NativeLocalEffectModelRead,
  index : Int32,
  observed_at : String,
) -> Unit raise NativeLocalFileEffectModelIssue {
  let limits = self.first._retained_models[0]._retained_limits
  guard self.acquisition.sources.get(index) is Some(capture) &&
    self.acquisition.captured_inputs.get(index) is Some(input) &&
    @rows.row_captured_input_source(input) is Some(source) &&
    self.acquisition.input_originals.get(index)
    is Some(WholeEffectInput(original, acquisition)) &&
    held.scan is None else {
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
  while true {
    let next = @execution_query.captured_source_cell_identity_next_capacity(
      scan,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    })
    grow_scan(next)
    let (done, _) = @execution_query.advance_captured_source_cell_identity(
        scan, 31, next,
      )
      .map_err(issue => NativeLocalEffectSourceIdentityIssue::Capture(issue))
      .require_model_effect_source_identity()
    if done {
      break
    }
  }
  let identity = @execution_query.finish_captured_source_cell_identity(scan)
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Capture(issue))
    .require_model_effect_source_identity()
  held.identities.push(identity)
  held.scan = None
  let graph = @strategy.checked_effect_computation_graph(
    @host.prepared_client_effect_computation_graph(self._retained_prepared),
  )
  let direct = @host.select_client_effect_direct_acquisition_occurrences(
    self._retained_prepared,
    limits.output_work,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  let (_, _, task) = @host.client_direct_acquisition_occurrence_at(
    direct, index,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  let logical = @host.issue_captured_whole_source_input_logical(
      graph,
      source,
      identity,
      original,
      task~,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Logical(issue))
    .require_model_effect_source_identity()
  held.logicals.push(logical)
  let captured = capture
    .capture()
    .unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    })
  let facts = @rows.row_input_acquisition_facts(acquisition)
  let observation = @rows.issue_row_input_source_evidence(
      acquisition,
      captured,
      identity,
      logical,
      @host.client_request_authority_scope_cid(self.first.request),
      facts.source_data_policy_cid,
      observed_at,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Observation(issue))
    .require_model_effect_source_identity()
  held.observations.push(observation)
}

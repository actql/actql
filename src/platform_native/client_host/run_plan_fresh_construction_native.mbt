///|
// The caller retains the actual compiler variant before entry. In particular,
// an Effect's Tasks wrapper and reservation closure are backed BEFORE they
// exist and remain included in every subsequent construction reservation.
fn native_funded_static_compilation_plan_view(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientRunCompilation,
  reserve : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
  explanation~ : (
    @host.ClientCompiledRun,
    (Int64, Int64, Int64) -> Result[Bool, NativeClientRunJournalIssue],
  )? = None,
) -> Result[(String, Bytes?), NativeClientRunJournalIssue] {
  // This reserves the quote/measurement machinery before even its first
  // geometry scan. Measurements below are DATA and never grant themselves.
  match native_prepare_static_plan_measurement(prepared, reserve) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (bytes, nodes, depth) = @host.prepared_client_artifact_limits(prepared)
  let mut carrier = None
  let mut refusal = None
  let geometry = match
    @host.measure_client_pure_compilation_static_plan_view(
      compilation,
      prepared,
      bytes,
      nodes,
      depth,
      before_carrier_measurement=Some(original => {
        guard @host.client_carrier_measurement_construction(
            original,
            max_depth=depth,
          )
          is Some(data) &&
          native_static_plan_carrier_measurement_working(data)
          is Some((r, e, raw)) else {
          refusal = Some(CapacityExceeded)
          return false
        }
        match reserve(r, e, raw) {
          Err(issue) => {
            refusal = Some(issue)
            false
          }
          Ok(_) => {
            carrier = Some(
              match carrier {
                None => data
                Some(previous) =>
                  @local.client_static_plan_carrier_construction_max(
                    previous, data,
                  )
              },
            )
            true
          }
        }
      }),
    ) {
    Ok(value) => value
    Err(_) => return Err(refusal.unwrap_or(UnsupportedPreparation))
  }
  guard carrier is Some(carrier) &&
    @local.client_fresh_static_plan_projection_layout(geometry, carrier)
    is Some((layout, view)) else {
    return Err(CapacityExceeded)
  }
  if explanation is Some((compiled, admit)) {
    match
      native_capture_funded_explanation(
        prepared,
        compiled,
        (bytes, nodes, depth),
        carrier,
        layout,
        view,
        admit,
      ) {
      Ok(Some(original)) => return Ok(original)
      Ok(None) => ()
      Err(issue) => return Err(issue)
    }
  }
  guard native_static_plan_projection_placement(layout) is Some(raw) else {
    return Err(CapacityExceeded)
  }
  let { retained_cost: retained, execution_cost: execution, .. } = layout
  match reserve(retained, execution, raw) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // The same immutable owner issues under its actual selected policy; neither
  // observation of larger DATA nor metadata funding changes that policy.
  @host.client_pure_compilation_static_plan_view(
    compilation, prepared, bytes, nodes, depth,
  )
  .map(wire => (wire, None))
  .map_err(_ => UnsupportedPreparation)
}

///|
// Measurement and emission use the same compiled Run and carrier inventory as
// the Plan. Optional capacity refusal leaves the already measured Plan usable.
fn native_capture_funded_explanation(
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  limits : (Int32, Int32, Int32),
  carrier : @host.ClientCarrierMeasurementConstruction,
  projection : @local.ClientStaticPlanProjectionLayout,
  view : @local.ClientStaticPlanCodecLayout,
  admit : (Int64, Int64, Int64) -> Result[Bool, NativeClientRunJournalIssue],
) -> Result[(String, Bytes?)?, NativeClientRunJournalIssue] {
  let (bytes, nodes, depth) = limits
  let facts_bytes = Int32::min(
    bytes, @host.client_local_run_explanation_facts_limit,
  )
  let controls = @local.explanation_capture_projection_control_bytes()
  guard @local.explanation_capture_measurement_bytes(facts_bytes)
    is Some(measurement) &&
    @local.client_static_plan_carrier_measurement_layout(carrier) is Some(names) &&
    @execution.checked_preparation_add_product(
      measurement,
      names.execution_cost,
      2L,
    )
    is Some(measure) &&
    @execution.checked_preparation_add_product(measure, controls, 1L)
    is Some(working) &&
    native_static_plan_variable_raw(facts_bytes.to_int64(), 0L, 0L, 32L, 0L, 0L)
    is Some(raw) else {
    return Ok(None)
  }
  match admit(0L, working, raw) {
    Ok(false) => return Ok(None)
    Ok(true) => ()
    Err(issue) => return Err(issue)
  }
  let geometry = match
    @host.measure_client_compiled_explanation_facts(
      compiled, prepared, facts_bytes, nodes, depth,
    ) {
    Ok(value) => value
    Err(
      InvalidReadLimits
      | Encoding(@encode.OutputLimit)
      | OriginalPlan(UnsupportedCompilation),
    ) => return Ok(None)
    Err(_) => return Err(UnsupportedPreparation)
  }
  guard @local.client_explanation_capture_projection_layout(
      projection, view, geometry, controls,
    )
    is Some(layout) &&
    native_static_plan_projection_placement(layout) is Some(placement) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: geometry.complete.0.to_int64(),
    })
    is Some(encoded) &&
    @execution.checked_preparation_add_product(
      layout.execution_cost,
      encoded,
      1L,
    )
    is Some(execution) &&
    @execution.preparation_representation_cost({
      // Only the Plan String, encoded Facts, and their return carriers escape.
      // Their parsed/sealed trees and the compiler projection remain in the
      // constructor's existing execution peak.
      record_headers: 6L,
      reference_slots: 5L,
      scalar_words: 3L,
      owned_utf16_units: view.wire_bytes,
      owned_wire_bytes: geometry.complete.0.to_int64(),
    })
    is Some(retained) &&
    retained <= execution else {
    return Ok(None)
  }
  match
    admit(
      retained,
      execution,
      Int64::max(
        placement,
        @resources.managed_byte_buffer_placement(geometry.complete.0.to_int64()),
      ),
    ) {
    Ok(false) => return Ok(None)
    Ok(true) => ()
    Err(issue) => return Err(issue)
  }
  guard @host.capture_client_structural_explanation_plan_original(
      compiled, prepared, bytes, nodes, depth,
    )
    is Ok((original, plan)) &&
    @host.seal_client_structural_explanation_facts(
      original, compiled, prepared, facts_bytes, nodes, depth,
    )
    is Ok(facts) else {
    return Err(UnsupportedPreparation)
  }
  Ok(
    Some(
      (plan, Some(@utf8.encode(@publication.run_evidence_value_json(facts)))),
    ),
  )
}

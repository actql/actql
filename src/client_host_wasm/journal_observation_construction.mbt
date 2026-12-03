///|
// One original saved observation: envelope + BOTH full child constructors +
// bounded extent measurement. This is an optional same-Root reservation, not
// another profile, policy allowance or Native/physical allocation statement.
fn journal_observation_construction_capacity(wire : String) -> (Int64, Int64)? {
  // Each child is a JSON string value in this physical envelope. Unescaping
  // cannot increase its UTF-8 length, and each resulting node needs a byte.
  // Keep the original decoder limits and fund this envelope's maximum shape.
  guard @scalar.admit_utf8_length(wire, 131072) is Ok(bytes) && bytes > 0 else {
    return None
  }
  let nodes = Int32::min(bytes, 8192)
  guard @publication.run_evidence_admission_construction_inventory(
      bytes, nodes, 64,
    )
    is Some(child) &&
    @decode.preserving_json_admission_construction_inventory(bytes, 8, 2)
    is Some(envelope) &&
    @encode.text_writer_construction_inventory(bytes, 8, 1) is Some(writer) &&
    @execution.preparation_representation_cost({
      record_headers: child.record_headers,
      reference_slots: child.reference_slots,
      scalar_words: child.scalar_words,
      owned_utf16_units: child.owned_utf16_units,
      owned_wire_bytes: child.owned_wire_bytes,
    })
    is Some(child_peak) &&
    @execution.preparation_representation_cost({
      record_headers: envelope.record_headers + writer.record_headers,
      reference_slots: envelope.reference_slots + writer.reference_slots,
      scalar_words: envelope.scalar_words + writer.scalar_words,
      owned_utf16_units: envelope.owned_utf16_units + writer.owned_utf16_units,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(envelope_peak) &&
    @execution.preparation_representation_cost({
      // Original keyed extent walk, TWO evidence outputs still held:
      // F=4*(64+1)+4*(0 contracts+2 evidence+1)=272.
      record_headers: 284L,
      reference_slots: 1112L,
      scalar_words: 1104L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(measurement) &&
    @execution.preparation_representation_cost({
      // Envelope expected-key Array construction3H/19R/2W; twelve
      // parse/admit/lookup/text/error/returned Result/Option carriers12H/12R/12W;
      // original paired metadata1H/2R. This already covers those outputs.
      // Resident Some1H/1R/1W, capture closure+Some2H/2R/1W,
      // and original resize/quote Some+tuple/control3H/3R/5W, plus the
      // scalar construction-issue passed through the fresh SDK prefix1W.
      // Cell's additional reference slot is in its ordinary row quote.
      record_headers: 22L,
      reference_slots: 39L,
      scalar_words: 22L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.preparation_representation_cost({
      record_headers: child.retained.record_headers,
      reference_slots: child.retained.reference_slots,
      scalar_words: child.retained.scalar_words,
      owned_utf16_units: child.retained_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(child_retention) &&
    @execution.preparation_representation_cost({
      // Escaping paired metadata and the cell's Some; its new reference
      // slot is separately present even on the ordinary outer-only path.
      record_headers: 2L,
      reference_slots: 4L,
      scalar_words: 1L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained_controls) &&
    @execution.checked_preparation_add_product(
      retained_controls, child_retention, 2L,
    )
    is Some(retention) &&
    @execution.checked_preparation_add_product(envelope_peak, child_peak, 2L)
    is Some(total) &&
    @execution.checked_preparation_add_product(total, measurement, 1L)
    is Some(total) &&
    @execution.checked_preparation_add_product(total, controls, 1L)
    is Some(total) else {
    return None
  }
  let extra = match @host.client_run_observation_plan_source_span(wire) {
    None => (0L, 0L)
    Some(span) => {
      // A Unicode code unit costs at most three UTF-8 bytes. Unescaping the
      // selected JSON String cannot increase this actual original extent.
      guard journal_observation_plan_capacity(Int32::min(bytes, 3 * span))
        is Some(value) else {
        return None
      }
      value
    }
  }
  guard @execution.checked_preparation_add_product(retention, extra.0, 1L)
    is Some(retention) &&
    @execution.checked_preparation_add_product(total, extra.1, 1L)
    is Some(total) else {
    return None
  }
  Some((retention, total))
}

///|
fn journal_observation_plan_capacity(bytes : Int32) -> (Int64, Int64)? {
  let nodes = Int32::min(bytes, 8192)
  guard @publication.run_evidence_admission_construction_inventory(
      bytes, nodes, 64,
    )
    is Some(codec) &&
    @decode.preserving_json_admission_construction_inventory(bytes, 8, 1)
    is Some(envelope) &&
    @encode.text_writer_construction_inventory(bytes, 8, 1) is Some(writer) &&
    @publication.saved_compiled_plan_validation_construction(nodes)
    is Some(plan) &&
    @publication.cold_static_plan_validation_construction(
      "plan_view",
      true,
      nodes,
      bytes.to_int64(),
      bytes,
      nodes,
      64,
    )
    is Some(view) &&
    @publication.cold_static_plan_validation_construction(
      "logical_map",
      true,
      nodes,
      bytes.to_int64(),
      bytes,
      nodes,
      64,
    )
    is Some(map) &&
    @execution.preparation_representation_cost({
      record_headers: codec.retained.record_headers + 5L,
      reference_slots: codec.retained.reference_slots + 7L,
      scalar_words: codec.retained.scalar_words + 2L,
      owned_utf16_units: codec.retained_utf16_units + bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: envelope.record_headers +
      writer.record_headers +
      plan.record_headers +
      view.owner.record_headers +
      map.owner.record_headers +
      64L,
      reference_slots: envelope.reference_slots +
      writer.reference_slots +
      plan.reference_slots +
      view.owner.reference_slots +
      map.owner.reference_slots +
      128L,
      scalar_words: envelope.scalar_words +
      writer.scalar_words +
      plan.scalar_words +
      view.owner.scalar_words +
      map.owner.scalar_words +
      64L,
      owned_utf16_units: envelope.owned_utf16_units +
      writer.owned_utf16_units +
      view.owned_utf16_units +
      map.owned_utf16_units,
      owned_wire_bytes: view.owned_wire_bytes +
      map.owned_wire_bytes +
      bytes.to_int64(),
    })
    is Some(envelope_peak) &&
    @execution.preparation_representation_cost({
      record_headers: codec.record_headers,
      reference_slots: codec.reference_slots,
      scalar_words: codec.scalar_words,
      owned_utf16_units: codec.owned_utf16_units,
      owned_wire_bytes: codec.owned_wire_bytes,
    })
    is Some(child_peak) &&
    @execution.checked_preparation_add_product(envelope_peak, child_peak, 3L)
    is Some(execution) else {
    return None
  }
  // The admitted Plan, view and logical-map binding share one physical Read.
  // All borrowed and temporary parser/identity data are covered until return.
  Some((retained, execution))
}

///|
fn journal_retained_observation_plan(
  plan : @host.ClientRunObservationPlan,
) -> Int64? {
  guard @publication.publication_contract_representation_extent(
      plan.plan,
      8192,
      64,
      2147483647,
    )
    is Ok(extent) else {
    return None
  }
  @execution.canonical_preparation_retained_bytes(
    extent.canonical,
    3L * extent.contract_records + extent.contract_strings + 3L,
    7L * extent.contract_records + 4L,
    5L * extent.contract_records + 2L,
    extent.contract_text_utf16_units + plan.view.length().to_int64(),
  )
}

///|
fn journal_observation_evidence_retention(
  original : @publication.RunEvidenceValue,
) -> Int64? {
  guard @publication.run_evidence_value_representation_extent(
      original, 8192, 64, 2147483647,
    )
    is Ok(extent) else {
    return None
  }
  @execution.canonical_preparation_retained_bytes(
    extent.canonical,
    3L * extent.contract_records + extent.contract_strings,
    7L * extent.contract_records,
    5L * extent.contract_records,
    extent.contract_text_utf16_units,
  )
}

///|
// Called only while the preconstructor reservation covers both outputs and
// their extent walk. Canonical arrays use ACTUAL backing, including spare slots.
fn journal_observation_retention(
  original : @host.ClientRunObservationOriginals,
) -> Int64? {
  guard journal_observation_evidence_retention(original.prepared())
    is Some(prepared) &&
    journal_observation_evidence_retention(original.authorization())
    is Some(authorization) &&
    @execution.preparation_representation_cost({
      // ClientRunObservationOriginals1H/3R + resident Some1H/1R/1W.
      // Each evidence's H6/R7/W5 includes its own wire_usage Some/tuple.
      record_headers: 2L,
      reference_slots: 4L,
      scalar_words: 1L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(prepared, authorization, 1L)
    is Some(total) &&
    @execution.checked_preparation_add_product(total, controls, 1L)
    is Some(total) else {
    return None
  }
  match original.plan() {
    None => Some(total)
    Some(plan) =>
      journal_retained_observation_plan(plan).bind(value => {
        @execution.checked_preparation_add_product(total, value, 1L)
      })
  }
}

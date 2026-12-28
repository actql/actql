///|
// Construction DATA only. The caller backs the scalar scan and these quote
// controls before calling this helper. The returned tuple is not admission.
// No output escapes measurement; its writers, cursors, and copied Graph arrays
// coexist with the outer plan measurement until the original call returns.
fn native_static_plan_carrier_measurement_working(
  data : @host.ClientCarrierMeasurementConstruction,
) -> (Int64, Int64, Int64)? {
  guard @local.client_static_plan_carrier_measurement_layout(data)
    is Some(layout) &&
    native_static_plan_variable_raw(
      layout.string_utf16_units,
      0L,
      0L,
      layout.reference_array_slots,
      layout.map_bucket_slots,
      0L,
    )
    is Some(variable_raw) else {
    return None
  }
  // Presence preparation has 8 reference fields and 11 scalar words. Sort
  // continuation has 8 reference slots and 15 scalar slots. Writer/checked
  // emission/operation records are smaller; count each scalar at native Int64
  // width so this endpoint also covers mixed Int/Int64 records.
  let record_raw = @resources.managed_record_placement(8L, 15L)
  Some((0L, layout.execution_cost, Int64::max(variable_raw, record_raw)))
}

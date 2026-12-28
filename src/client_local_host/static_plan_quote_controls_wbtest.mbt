///|
test "static plan control budget covers tags on every quoted record" {
  let retained = client_static_plan_quote_construction_bytes()
  assert_eq(
    @execution.preparation_representation_cost({
      ..static_plan_quote_controls,
      scalar_words: static_plan_quote_controls.scalar_words +
      static_plan_quote_controls.record_headers,
    }),
    Some(retained),
  )
  assert_true(client_static_plan_measurement_construction_bytes(0) is None)
  let one = client_static_plan_measurement_construction_bytes(1).unwrap()
  let two = client_static_plan_measurement_construction_bytes(2).unwrap()
  assert_eq(two - one, static_plan_geometry_frame_bytes)
}

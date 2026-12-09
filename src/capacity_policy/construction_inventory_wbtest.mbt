///|
test "policy constructor inventory bounds all optional original scalar fields" {
  // Fixed schema preimage: [required fields, optional fields], excluding version.
  let schema = @encode.hashing_writer(4096, 100, 4)
  @encode.begin_array(schema)
  for group in [fields, optional_fields] {
    @encode.begin_array(schema)
    for field in group {
      @encode.string_value(schema, field)
    }
    @encode.end_array(schema)
  }
  @encode.end_array(schema)
  assert_eq(
    @encode.finish_hash(schema),
    "ee96acd5592821a83ae9d421089f648e3522155dc67e525c26bf3391488c2fc4",
  )
  let inventory = policy_construction_inventory().unwrap()
  let values : Map[String, Int64] = Map([])
  for field in fields {
    values[field] = 9007199254740991L
  }
  for field in optional_fields {
    values[field] = 9007199254740991L
  }
  let original : Policy = { cid: "borrowed", values, }
  let writer = @encode.writer(10000, 100, 2)
  emit(original, writer)
  let wire = @encode.finish(writer)
  assert_true(wire.length() <= inventory.source_wire_bytes_upper)
  assert_eq(values.length(), inventory.map_entries_upper)
  assert_eq(
    @map_capacity.map_bucket_capacity(values),
    inventory.map_backing_slots_upper,
  )
  let mut units = "version".length() + "actql-capacity-host-policy/0.1".length()
  for field in fields {
    units += field.length()
  }
  for field in optional_fields {
    units += field.length()
  }
  assert_eq(units, inventory.source_text_utf16_upper)
  // Reconcile retained logical owners with actual Map occupancy/capacity.
  let n = values.length().to_int64()
  let capacity = @map_capacity.map_bucket_capacity(values).to_int64()
  assert_true(inventory.record_headers >= 4L + 3L * n)
  assert_true(inventory.reference_slots >= 4L + 5L * n)
  assert_true(inventory.scalar_words >= 5L + 5L * n + capacity)
}

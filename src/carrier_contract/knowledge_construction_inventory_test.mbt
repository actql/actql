///|
test "original known fields retain same contracts with separate schema and knowledge copies" {
  let q = @carrier_contract.unqualified_rows_construction_inventory(2, 1).unwrap()
  assert_eq(q.retained, {
    record_headers: 28L,
    reference_slots: 85L,
    // Knowledge and projected-field Presence/contract tags stay retained.
    scalar_words: 25L,
  })
  assert_eq(q.scratch, {
    record_headers: 242L,
    reference_slots: 449L,
    scalar_words: 772L,
  })
  assert_eq(q.scratch_utf16_units, 22L)
  assert_eq(
    @carrier_contract.unqualified_rows_retained_extent(2, 2),
    Some({ record_headers: 44L, reference_slots: 132L, scalar_words: 42L, }),
  )
  let original = @value.primitive(NumberType, nullable=false)
  let knowledge = @carrier_contract.rows(
    [
      (@row.Unqualified("b"), Some(original)),
      (@row.Unqualified("a"), Some(original)),
    ],
    field_set=Closed,
    max_fields=2,
    max_name_bytes=2,
  ).unwrap()
  assert_eq(@carrier_contract.field_count(knowledge), 2)
  assert_true(
    physical_equal(
      @carrier_contract.field_at(knowledge, 0).unwrap().contract.unwrap(),
      original,
    ),
  )
  assert_true(@carrier_contract.complete_schema(knowledge) is Some(_))
  assert_true(@carrier_contract.typed_rows_construction_inventory(-1) is None)
  assert_true(@carrier_contract.unqualified_rows_retained_extent(0, -1) is None)
}

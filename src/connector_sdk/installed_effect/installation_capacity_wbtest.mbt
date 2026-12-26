///|
test "installed method and selection counts use one tariff in all binding shapes" {
  let shapes : Array[InstalledBindingShape] = [
    OperationFamilies(kinds=3),
    OrderedFields(fields=2, input_units=100, retained_units=20, key_lookups=1),
    MappingIndex(
      mappings=1,
      fields=2,
      resources=2,
      input_units=100,
      operation_units=20,
      observed_reads=3,
    ),
  ]
  let captured_view = @execution.preparation_representation_cost({
    ..@execution.empty_preparation_units(),
    record_headers: 2L,
    reference_slots: 14L,
  }).unwrap()
  let selection = @execution.preparation_representation_cost({
    ..@execution.empty_preparation_units(),
    reference_slots: 3L,
  }).unwrap()
  for shape in shapes {
    let original = installed_binding_capacity(shape, methods=12).unwrap()
    let captured = installed_binding_capacity(shape, methods=13).unwrap()
    assert_eq(captured.retained_bytes - original.retained_bytes, captured_view)
    assert_eq(
      captured.execution_bytes - original.execution_bytes,
      captured_view,
    )
    for
      quote in [
        installed_binding_capacity(shape, methods=12, member_operations=1),
        installed_binding_capacity(shape, methods=12, row_operations=1),
        installed_binding_capacity(shape, methods=12, credentials=1),
      ] {
      let selected = quote.unwrap()
      assert_eq(selected.retained_bytes - original.retained_bytes, selection)
      assert_eq(selected.execution_bytes - original.execution_bytes, selection)
    }
    assert_true(installed_binding_capacity(shape, methods=0) is None)
    assert_true(
      installed_binding_capacity(shape, methods=1, credentials=-1) is None,
    )
  }
}

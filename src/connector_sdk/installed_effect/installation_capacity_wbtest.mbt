///|
test "installed method and selection counts use one tariff in all binding shapes" {
  let shapes : Array[InstalledBindingShape] = [
    OperationFamilies(kinds=3),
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

///|
test "installed mapping quote separates borrowed input workspace from retained operation text" {
  fn mapping_quote(fields, input_units, operation_units) {
    installed_binding_capacity(
      MappingIndex(
        mappings=1,
        fields~,
        resources=2,
        input_units~,
        operation_units~,
        observed_reads=3,
      ),
      methods=12,
    )
  }

  assert_true(mapping_quote(0, 64, 12) is None)
  assert_true(mapping_quote(1, 0, 12) is None)
  assert_true(mapping_quote(1, 64, -1) is None)
  let original = mapping_quote(3, 4096, 200).unwrap()
  let larger_borrow = mapping_quote(3, 8192, 200).unwrap()
  let larger_return = mapping_quote(3, 8192, 400).unwrap()
  assert_eq(larger_borrow.retained_bytes, original.retained_bytes)
  assert_true(larger_borrow.execution_bytes > original.execution_bytes)
  assert_true(larger_return.retained_bytes > larger_borrow.retained_bytes)
}

///|
test "Model scope index retains the same captured input in scope order" {
  let earlier : ModelScopeIndexLocation = {
    scope_cid: "sha256:" + "a".repeat(64),
    input_cid: "sha256:" + "b".repeat(64),
  }
  let later : ModelScopeIndexLocation = {
    scope_cid: "sha256:" + "c".repeat(64),
    input_cid: "sha256:" + "d".repeat(64),
  }
  let original = prepare_model_scope_index_append(None, later, _ => true)
    .unwrap()
    .unwrap()
  let updated = prepare_model_scope_index_append(
      Some((0L, original)),
      earlier,
      _ => true,
    )
    .unwrap()
    .unwrap()
  let locations = read_model_scope_index(1L, updated).unwrap()
  assert_eq(locations[0].scope_cid, earlier.scope_cid)
  assert_eq(locations[1].input_cid, later.input_cid)
  assert_true(
    prepare_model_scope_index_append(Some((1L, updated)), earlier, _ => true)
    is Ok(None),
  )
  assert_true(
    prepare_model_scope_index_append(
      Some((1L, updated)),
      { ..earlier, input_cid: later.input_cid, },
      _ => true,
    )
    is Err(ForeignOriginal),
  )
  assert_true(read_model_scope_index(0L, updated) is None)
  assert_true(
    read_model_scope_index(0L, @utf8.encode("é" + "a".repeat(140))) is None,
  )
  assert_true(
    prepare_model_scope_index_append(None, earlier, _ => false) is Err(Limit),
  )
}

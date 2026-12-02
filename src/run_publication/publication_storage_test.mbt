///|
test "publication Store retains the scoped index key and the exact CID pointer" {
  let fixture = commit_read_fixture()
  let index = fixture.originals[7]
  let identity = @run_publication.publication_contract_identity(index)
  let scope = @run_publication.project_public_index_read(index).unwrap()
  let (key, body) = @run_publication.publication_store_index_row(
    index, 65536, 4096, 32,
  ).unwrap()
  assert_eq(
    key,
    @run_publication.publication_index_scope_storage_key(
      scope.namespace_id,
      scope.authority_scope_cid,
      scope.run_definition_cid,
      65536,
      4096,
      32,
    ).unwrap(),
  )
  assert_eq(
    body.length(),
    @run_publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES,
  )
  assert_eq(
    @run_publication.admit_publication_store_contract_pointer(body),
    Some(identity),
  )
  assert_eq(
    @run_publication.admit_publication_store_contract_pointer(
      @utf8.encode("sha256:" + "g".repeat(64)),
    ),
    None,
  )
  assert_eq(
    @run_publication.admit_publication_store_contract_pointer(
      @utf8.encode(identity + " "),
    ),
    None,
  )
}

///|
test "publication contracts keep their original order in a bounded write window" {
  let fixture = commit_read_fixture()
  commit_read_complete(fixture.preparation, 64) |> ignore
  let view = fixture.preparation.finish_view().unwrap()
  let (rows, extent) = fixture.preparation
    .view_store_contract_window(view, 0, 16)
    .unwrap()
  assert_eq(rows.length(), 14)
  let mut expected_extent = 8
  for ordinal, row in rows {
    let original = fixture.originals[ordinal]
    assert_true(row.kind is ContractWire)
    assert_eq(row.key, @run_publication.publication_contract_identity(original))
    assert_eq(row.wire, @run_publication.publication_contract_json(original))
    expected_extent += 12 + 71 + @utf8.encode(row.wire).length()
  }
  assert_eq(extent, expected_extent)
  let (subset, _) = fixture.preparation
    .view_store_contract_window(view, 5, 3)
    .unwrap()
  assert_eq(
    subset.map(row => row.key),
    rows[5:8].to_owned().map(row => row.key),
  )
  assert_true(
    fixture.preparation.view_store_contract_window(view, 14, 16)
    is Err(CommitEncoding),
  )
}

///|
test "publication transfer field preserves UTF-8 and admits the full body limit" {
  let key = "sha256:" + "a".repeat(64)
  let unicode = @run_publication.publication_store_window_row(
    ContractWire,
    key,
    "é😀",
  ).unwrap()
  assert_eq(unicode.wire_bytes, 6)
  let large = "x".repeat(1048576)
  let row = @run_publication.publication_store_window_row(
    ContractWire,
    key,
    large,
  ).unwrap()
  assert_eq(row.wire_bytes, 1048576)
  assert_eq(
    8 + @run_publication.publication_store_window_row_extent(row),
    1048667,
  )
  assert_true(
    8 + @run_publication.publication_store_window_row_extent(row) <=
    @run_publication.PUBLICATION_STORE_MAX_WINDOW_BYTES,
  )
  assert_true(
    @run_publication.publication_store_window_row(
      ContractWire,
      key,
      large + "y",
    )
    is None,
  )
}

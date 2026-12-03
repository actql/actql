///|
test "Saved recovery groups the original index and contracts without mixing Stores" {
  let key = "sha256:" + "a".repeat(64)
  let cid = "sha256:" + "b".repeat(64)
  let pointer = @utf8.encode(cid)
  let fences = [
    ("client_runs", key, 3L, b"run"),
    ("public_index", key, 0L, pointer),
    ("publication_contract", cid, 0L, b"contract"),
  ]
  let calls = []
  let groups = []
  let result = compare_local_sdk_saved_fence_rows(
    fences,
    (table, key) => {
      calls.push(table)
      Ok(Some({ key, revision: 3L, body: b"run", }))
    },
    Some((size, borrow) => {
      groups.push((size, borrow().map(row => row.namespace_name)))
      Ok(true)
    }),
    -32,
  )
  assert_eq(result, Ok(()))
  assert_eq(calls, ["client_runs"])
  assert_eq(groups, [
    (
      24 + 12 + 71 + 71 + 24 + 20 + 71 + 8,
      ["public_index", "publication_contract"],
    ),
  ])
}

///|
test "Saved recovery stops after the exact group changes or the Read refuses return" {
  let key = "sha256:" + "a".repeat(64)
  let cid = "sha256:" + "b".repeat(64)
  let fences = [
    ("public_index", key, 0L, @utf8.encode(cid)),
    ("publication_contract", cid, 0L, b"contract"),
    ("client_runs", key, 1L, b"run"),
  ]
  for response in [Ok(false), Err(-41)] {
    let mut comparisons = 0
    let mut points = 0
    let actual = compare_local_sdk_saved_fence_rows(
      fences,
      (_, _) => {
        points += 1
        Err(-99)
      },
      Some((_, _) => {
        comparisons += 1
        response
      }),
      -32,
    )
    assert_eq(actual, if response is Ok(_) { Err(-32) } else { Err(-41) })
    assert_eq(comparisons, 1)
    assert_eq(points, 0)
  }
}

///|
test "Saved recovery preserves the scalar extent cut and resumes at the next exact group" {
  let key = "sha256:" + "a".repeat(64)
  let cid = "sha256:" + "b".repeat(64)
  let last = "sha256:" + "c".repeat(64)
  let body = Bytes::make(16384, 1)
  let fences = [
    ("public_index", key, 0L, @utf8.encode(cid)),
    ("publication_contract", cid, 0L, body),
    ("publication_contract", key, 0L, b"index"),
    ("publication_contract", last, 0L, b"last"),
  ]
  let points = []
  let groups = []
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32] = (
    table,
    key,
  ) => {
    points.push(key)
    Ok(
      fences
      .iter()
      .find_first(fence => fence.0 == table && fence.1 == key)
      .map(value => { key, revision: value.2, body: value.3, }),
    )
  }
  let compare : (Int32, () -> Array[@host.ClientJournalPhysicalExactRow]) -> Result[
    Bool,
    Int32,
  ] = (size, borrow) => {
    groups.push((size, borrow().map(row => row.row.key)))
    Ok(true)
  }
  assert_eq(
    compare_local_sdk_saved_fence_rows(fences, read, Some(compare), -32),
    Ok(()),
  )
  assert_eq(points, [key, cid])
  assert_eq(groups, [(2 * (24 + 20 + 71) + 9, [key, last])])
}

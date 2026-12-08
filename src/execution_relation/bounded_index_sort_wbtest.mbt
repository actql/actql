///|
test "bounded index sort is stable and observes cancellation" {
  let control = @bounded.control()
  let values = [3, 1, 2, 1]
  let execution = start_bounded_index_sort(control, values.length(), fn(a, b) {
    Ok(values[a] - values[b])
  }).unwrap()
  let mut sorted = None
  let mut advances = 0
  while sorted is None {
    advances += 1
    match advance_bounded_index_sort(execution, 1).unwrap() {
      BoundedIndexSortContinue => ()
      BoundedIndexSortComplete(value) => sorted = Some(value)
      BoundedIndexSortFailed(_) => fail("unexpected sort failure")
      BoundedIndexSortStopped(_) => fail("unexpected sort stop")
    }
  }
  assert_true(advances > values.length())
  assert_eq(sorted.unwrap(), [1, 3, 2, 0])
  assert_true(cleanup_bounded_index_sort(execution))

  let cancel_control = @bounded.control()
  let cancelled = start_bounded_index_sort(cancel_control, 100, fn(a, b) {
    Ok(a - b)
  }).unwrap()
  assert_true(
    advance_bounded_index_sort(cancelled, 1).unwrap()
    is BoundedIndexSortContinue,
  )
  assert_true(@bounded.request_cancel(cancel_control))
  assert_true(
    advance_bounded_index_sort(cancelled, 1).unwrap()
    is BoundedIndexSortStopped(@bounded.Cancelled),
  )
  assert_true(cleanup_bounded_index_sort(cancelled))
}

///|
test "bounded index sort stops between merge batches" {
  let control = @bounded.control()
  let visits = Ref(0)
  let sort = start_bounded_index_sort(control, 16, (a, b) => {
    visits.val += 1
    Ok(b - a)
  }).unwrap()
  while visits.val == 0 {
    assert_true(
      advance_bounded_index_sort(sort, 8).unwrap() is BoundedIndexSortContinue,
    )
  }
  let previous = visits.val
  assert_true(previous <= 8)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_index_sort(sort, 8).unwrap()
    is BoundedIndexSortStopped(@bounded.Cancelled),
  )
  assert_eq(visits.val, previous)
  assert_true(cleanup_bounded_index_sort(sort))
}

///|
test "prepared keys read and charge each row once at the exact resource boundary" {
  // Reserve a header, two cells with one box each, and two index arrays.
  let required_slots = 1 + 2 * 2 + 2 * 2
  let width = 16
  let passes = 1L + sort_merge_levels(2)
  let charged = 2 * (1 + 1 + width) * passes.to_int()
  for
    (slots, work, succeeds) in [
      (required_slots, charged, true),
      (required_slots, charged - 1, false),
    ] {
    let workspace = row_workspace(slots)
    let keys = prepare_sort_keys(workspace, 2, 1, passes).unwrap()
    let control : ControlBudget = { remaining: work, max_frames: 1, }
    let reads = Ref(0)
    let filled = collect_sort_keys(keys, control, 2, (_row, _term) => {
      reads.val += 1
      Ok(Some(Text("😀".repeat(4))))
    })
    assert_eq(reads.val, 2)
    if succeeds {
      assert_true(filled is Ok(2))
      let sort = start_prepared_index_sort(@bounded.control(), workspace, 2, (
        left,
        right,
      ) => {
        compare_prepared_scalar(
          prepared_sort_cell(keys, left, 0),
          prepared_sort_cell(keys, right, 0),
          false,
          false,
        )
      }).unwrap()
      assert_true(
        advance_bounded_index_sort(sort, 16).unwrap()
        is BoundedIndexSortComplete([0, 1]),
      )
      assert_eq(control.remaining, 0)
      assert_eq(workspace.peak, required_slots)
      assert_true(cleanup_bounded_index_sort(sort))
      release_slots(workspace, 4)
    } else {
      assert_true(filled is Err(RowLimit))
      assert_eq(keys.filled, 1)
    }
    release_sort_keys(workspace, keys)
    assert_eq(workspace.live, 0)
  }
  let workspace = row_workspace(required_slots - 1)
  let keys = prepare_sort_keys(workspace, 2, 1, passes).unwrap()
  assert_true(
    start_prepared_index_sort(@bounded.control(), workspace, 2, (_, _) => Ok(0))
    is None,
  )
  release_sort_keys(workspace, keys)
  assert_eq(workspace.live, 0)
}

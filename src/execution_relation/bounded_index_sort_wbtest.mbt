///|
fn start_bounded_index_sort(
  control : @bounded.Control,
  count : Int32,
  compare : (Int32, Int32) -> Result[Int32, RowIssue],
) -> BoundedIndexSort? {
  start_bounded_index_sort_stepped(control, count, (left, right) => {
    compare(left, right).map(value => Some(value))
  })
}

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
test "bounded index sort keeps a pending comparison across resumes" {
  let values = [3, 1, 2, 1]
  let pair = Ref((-1, -1))
  let visits = Ref(0)
  let execution = start_bounded_index_sort_stepped(
    @bounded.control(),
    values.length(),
    (left, right) => {
      if visits.val == 0 {
        pair.val = (left, right)
      } else if pair.val != (left, right) {
        return Err(InvalidRows)
      }
      visits.val += 1
      if visits.val < 4 {
        Ok(None)
      } else {
        visits.val = 0
        Ok(Some(values[left] - values[right]))
      }
    },
  ).unwrap()
  let mut sorted = None
  let mut advances = 0
  while sorted is None && advances < 100 {
    advances += 1
    match advance_bounded_index_sort(execution, 1).unwrap() {
      BoundedIndexSortContinue => ()
      BoundedIndexSortComplete(value) => sorted = Some(value)
      BoundedIndexSortFailed(_) | BoundedIndexSortStopped(_) =>
        fail("stepped comparison did not complete")
    }
  }
  assert_eq(sorted.unwrap(), [1, 3, 2, 0])
  assert_true(advances > 15)
  assert_true(cleanup_bounded_index_sort(execution))
}

///|
test "bounded index sort can stop during a pending comparison" {
  let control = @bounded.control()
  let visits = Ref(0)
  let execution = start_bounded_index_sort_stepped(control, 2, (_, _) => {
    visits.val += 1
    Ok(None)
  }).unwrap()
  let mut polls = 0
  while visits.val == 0 && polls < 10 {
    polls += 1
    assert_true(
      advance_bounded_index_sort(execution, 1).unwrap()
      is BoundedIndexSortContinue,
    )
  }
  assert_eq(visits.val, 1)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_index_sort(execution, 1).unwrap()
    is BoundedIndexSortStopped(@bounded.Cancelled),
  )
  assert_eq(visits.val, 1)
  assert_true(cleanup_bounded_index_sort(execution))
}

///|
test "bounded index sort stops within an advance before charging another step" {
  let control = @bounded.control()
  let charges = Ref(0)
  let comparisons = Ref(0)
  let execution = start_bounded_index_sort_stepped(
    control,
    2,
    (_, _) => {
      comparisons.val += 1
      @bounded.request_cancel(control) |> ignore
      Ok(None)
    },
    before_step=Some(() => {
      charges.val += 1
      true
    }),
  ).unwrap()
  let poll = advance_bounded_index_sort(execution, 64).unwrap()
  assert_true(poll is BoundedIndexSortStopped(@bounded.Cancelled))
  assert_eq(comparisons.val, 1)
  // Two index slots, one merge group, then the pending comparison.
  assert_eq(charges.val, 4)
  assert_eq(execution.reported_work, 4L)
  assert_true(cleanup_bounded_index_sort(execution))
}

///|
test "numeric index entries keep stable order and release keys for either merge parity" {
  for count in [0, 1, 4, 5, 8, 9] {
    let workspace = row_workspace(4 + count * 3)
    let entries = reserve_numeric_sort_entries(workspace, count, 2).unwrap()
    assert_eq(workspace.live, if count < 2 { 0 } else { workspace.limit })
    let execution = start_bounded_index_sort_stepped(
      @bounded.control(),
      count,
      (left, right) => Ok(Some(left % 3 - right % 3)),
      numeric_entries=entries,
    ).unwrap()
    let mut sorted = None
    for _ in 0..<256 {
      match advance_bounded_index_sort(execution, 1).unwrap() {
        BoundedIndexSortContinue => ()
        BoundedIndexSortComplete(indices) => {
          sorted = Some(indices)
          break
        }
        _ => fail("numeric index sort did not complete")
      }
    }
    let expected = []
    for key in 0..<3 {
      for row in 0..<count {
        if row % 3 == key {
          expected.push(row)
        }
      }
    }
    assert_eq(sorted.unwrap(), expected)
    assert_true(cleanup_bounded_index_sort(execution))
    if entries is Some(entries) {
      assert_true(entries.rows.is_empty())
    }
    assert_eq(workspace.live, 0)
  }
}

///|
test "numeric sort cache is funded before use and returned after cancellation" {
  let requests : Array[Int64] = []
  let growth = working_growth_fixture(bytes => {
    requests.push(bytes)
    Ok(())
  })
  let workspace = { ..row_workspace(14), growth: Some(growth), }
  assert_true(reserve_slots(workspace, 4))
  let entries = reserve_numeric_sort_entries(workspace, 2, 2).unwrap().unwrap()
  assert_eq(requests, [2560L])
  assert_eq(workspace.live, 14)
  let control = @bounded.control()
  let execution = start_bounded_index_sort_stepped(
    control,
    2,
    (_, _) => Ok(Some(0)),
    numeric_entries=Some(entries),
  ).unwrap()
  assert_true(
    advance_bounded_index_sort(execution, 1).unwrap()
    is BoundedIndexSortContinue,
  )
  assert_eq(entries.rows.length(), 1)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_index_sort(execution, 1).unwrap()
    is BoundedIndexSortStopped(@bounded.Cancelled),
  )
  assert_true(cleanup_bounded_index_sort(execution))
  assert_true(entries.rows.is_empty())
  assert_eq(workspace.live, 4)
  assert_eq(growth.slots, 4)
}

///|
test "numeric sort chooses the original buffer at the structural boundary and rejects unfunded growth" {
  let requests : Array[Int64] = []
  let growth = working_growth_fixture(bytes => {
    requests.push(bytes)
    Err(WorkspaceBudgetUnavailable)
  })
  let short = { ..row_workspace(13), growth: Some(growth), }
  assert_true(reserve_slots(short, 4))
  assert_true(reserve_numeric_sort_entries(short, 2, 2).unwrap() is None)
  assert_eq(short.live, 4)
  assert_eq(requests, [])
  let exact = { ..row_workspace(14), growth: Some(growth), live: 4, peak: 4, }
  assert_true(reserve_numeric_sort_entries(exact, 2, 2) is Err(RowLimit))
  assert_eq(requests, [2560L])
  assert_eq(exact.live, 4)
  assert_eq(growth.slots, 4)
}

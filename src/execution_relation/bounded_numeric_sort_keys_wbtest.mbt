///|
fn initial_numeric_sort_test_comparison() -> BoundedRowComparison {
  {
    left: -1,
    right: -1,
    terms: 0,
    term: 0,
    phase: -1,
    offset: 0,
    charge: { offset: 0, next: 0, remaining: 0, },
    tree: NoRowComparison,
  }
}

///|
test "borrowed numeric keys preserve each comparison step and debit" {
  let keys : FixedArray[Double] = [0.0, 3.0, -0.0, 2.0, 0.0, 3.0, 1.0, 1.0]
  let orders : Array[ColumnOrder] = [
    { column: 0, descending: false, nulls_first: false, },
    { column: 1, descending: true, nulls_first: false, },
  ]
  for (left, right) in [(0, 1), (0, 2), (0, 3), (3, 0)] {
    for work in [0, 1, 2] {
      let original = initial_numeric_sort_test_comparison()
      let prefetch = initial_numeric_sort_test_comparison()
      let original_budget : ControlBudget = { remaining: work, max_frames: 0, }
      let prefetch_budget : ControlBudget = { remaining: work, max_frames: 0, }
      for _ in 0..<10 {
        let expected = bounded_row_comparison_step_with(
            original,
            orders,
            original_budget,
            (row, term) => Some(Number(keys[row * 2 + term])),
            left,
            right,
            2,
          )
          |> binding_sort_comparison_result
        let actual = compare_borrowed_numeric_sort_keys(
          (row, term) => Some(keys[row * 2 + term]),
          prefetch,
          orders,
          prefetch_budget,
          left,
          right,
        )
        match (actual, expected) {
          (Ok(actual), Ok(expected)) => assert_eq(actual, expected)
          (Err(RowLimit), Err(RowLimit)) => ()
          _ => fail("borrowed numeric comparison changed the comparison result")
        }
        assert_eq(prefetch_budget.remaining, original_budget.remaining)
        if !(expected is Ok(None)) {
          break
        }
      }
    }
  }
}

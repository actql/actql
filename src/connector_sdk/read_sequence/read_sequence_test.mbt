///|
test "physical requests share one exact budget and ordinal" {
  let sequence = @read_sequence.start({ max_requests: 3, max_rows: 10L, })
  assert_eq(
    sequence.spend_requests(),
    Ok({ first_ordinal: 0, remaining_requests: 2, }),
  )
  assert_eq(
    sequence.spend_requests(),
    Ok({ first_ordinal: 1, remaining_requests: 1, }),
  )
  assert_eq(
    sequence.spend_requests(),
    Ok({ first_ordinal: 2, remaining_requests: 0, }),
  )
  assert_eq(sequence.spend_requests(), Err(RequestLimit))
}

///|
test "an oversized page leaves the rows and its cursor unspent" {
  let sequence = @read_sequence.start({ max_requests: 4, max_rows: 2L, })
  assert_eq(
    sequence.accept_page(rows=3, next_cursor=Some("next")),
    Refused(RowLimit),
  )
  assert_eq(
    sequence.accept_page(rows=2, next_cursor=Some("next")),
    Continue(cursor="next", remaining_rows=0L),
  )
  assert_eq(sequence.accept_page(rows=0, next_cursor=None), Finished)
}

///|
test "cursor history is exact and local to one read" {
  let limits : @read_sequence.Limits = { max_requests: 5, max_rows: 4L, }
  let sequence = @read_sequence.start(limits)
  assert_eq(
    sequence.accept_page(rows=1, next_cursor=Some("é")),
    Continue(cursor="é", remaining_rows=3L),
  )
  assert_eq(
    sequence.accept_page(rows=1, next_cursor=Some("e\u0301")),
    Continue(cursor="e\u0301", remaining_rows=2L),
  )
  assert_eq(
    sequence.accept_page(rows=1, next_cursor=Some("é")),
    Refused(RepeatedCursor),
  )
  assert_eq(
    sequence.accept_page(rows=1, next_cursor=Some("fresh")),
    Continue(cursor="fresh", remaining_rows=1L),
  )
  assert_eq(
    @read_sequence.start(limits).accept_page(rows=1, next_cursor=Some("é")),
    Continue(cursor="é", remaining_rows=3L),
  )
}

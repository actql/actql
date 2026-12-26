///|
test "collection groups expand map and vector backing only once" {
  let child : CollectionConstructionExtent = {
    record_headers: 1L,
    reference_slots: 2L,
    scalar_words: 3L,
  }
  let result = collection_layout_extent([
    Records(3L, headers=2L, references=4L, words=5L),
    Instances(2L, child, copies=3L),
    ReferenceArrays(2L, arrays=1L, items=4L),
    ScalarArrays(1L, arrays=2L, items=3L),
    Maps(2L, maps=1L, entries=2L),
  ]).unwrap()
  // Six records, six already expanded child groups, two of each
  // container, eight reference items, three scalar items and four entries.
  assert_eq(result.record_headers, 54L)
  assert_eq(result.reference_slots, 156L)
  assert_eq(result.scalar_words, 168L)
}

///|
test "collection groups check factors, accumulation and backing growth" {
  let max = 9223372036854775807L
  let exact = Records(max, headers=1L, references=0L, words=0L)
  let one = Records(1L, headers=1L, references=0L, words=0L)
  let empty = collection_layout_extent([]).unwrap()
  assert_eq(collection_layout_extent([exact]).unwrap().record_headers, max)
  assert_true(collection_layout_extent([exact, one]) is None)
  assert_true(collection_layout_extent([one, exact]) is None)
  for
    invalid in [
      Records(-1L, headers=0L, references=0L, words=0L),
      Records(0L, headers=0L, references=0L, words=-1L),
      Instances(max, empty, copies=2L),
      Instances(0L, { ..empty, reference_slots: -1L, }, copies=2L),
      ReferenceArrays(max, arrays=0L, items=2L),
      ScalarArrays(max, arrays=1L, items=0L),
      Maps(max, maps=0L, entries=1L),
    ] {
    assert_true(collection_layout_extent([invalid, one]) is None)
    assert_true(collection_layout_extent([one, invalid]) is None)
  }
}

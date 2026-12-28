///|
test "original HTTP deadline gives a tie to the operation timer" {
  for
    (expires, requested_keyed, remaining, keyed) in [
      (189.0, false, 89.0, false),
      (189.0, true, 89.0, true),
      (190.0, true, 90.0, false),
      (191.0, true, 90.0, false),
    ] {
    let selected = @connector_io.original_http_deadline(
      100.0, expires, 90.0, requested_keyed,
    )
    assert_eq((selected.remaining, selected.keyed), (remaining, keyed))
  }
}

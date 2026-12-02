///|
test "short ROWS frame preserves boundary and supplies only the implicit end" {
  for
    (text, boundary) in [
      ("UNBOUNDED PRECEDING", @query_syntax.FrameBoundary::UnboundedPreceding),
      ("CURRENT ROW", @query_syntax.FrameBoundary::CurrentRow),
      ("2 PRECEDING", @query_syntax.FrameBoundary::Preceding(2L)),
      (
        "@before PRECEDING",
        @query_syntax.FrameBoundary::PrecedingParameter("before"),
      ),
    ] {
    let query = @query_syntax.parse_query(
      "SELECT SUM(amount) OVER (ORDER BY id ROWS " +
      text +
      ") AS total FROM orders",
      query_limits(),
    ).unwrap()
    match @query_syntax.operation_at(query, 0) {
      Some(Analytic(projections)) => {
        let frame = projections[0].analytic.unwrap().window.frame.unwrap()
        assert_eq(frame.start, boundary)
        assert_true(frame.end is CurrentRow)
      }
      _ => fail("short ROWS aggregate must retain its analytic operation")
    }
  }
}

///|
test "read budgets reject before encoding invalid views and preserve control reasons" {
  let control : HttpReadView = Control
  let mut encoded = 0
  let measure = () => {
    encoded += 1
    1025.0
  }
  assert_eq(
    control.issue(false, 1024.0, measure),
    Some("InvalidClientHostControlOperationLookup"),
  )
  assert_eq(HttpReadView::Plan.issue(true, 1024.0, measure), None)
  assert_eq(encoded, 0)
  assert_eq(control.issue(true, 1025.0, measure), None)
  assert_eq(control.issue(true, 1024.0, measure), Some("RunControlReadLimit"))
  assert_eq(encoded, 2)
}

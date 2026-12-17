///|
test "resident source progression stops before asking for another task after a failed consumer" {
  let inspected = Ref(0)
  let completed = Ref(Ok(()))
  let executed = []
  let next = () => {
    inspected.val += 1
    Ok(Some(inspected.val))
  }
  for task in resident_source_compute_tasks(next, completed) {
    executed.push(task)
    if task == 2 {
      completed.val = Err(AuthorizationDenied)
    }
  }
  assert_eq(executed, [1, 2])
  assert_eq(inspected.val, 2)
  assert_true(completed.val is Err(AuthorizationDenied))
}

///|
test "resident source progression reports a graph refusal without executing an extra task" {
  let completed = Ref(Ok(()))
  let executed = []
  for
    task in resident_source_compute_tasks(
      () => Err(@resident.Unavailable),
      completed,
    ) {
    executed.push(task)
  }
  assert_true(executed.is_empty())
  assert_true(completed.val is Err(Work(@resident.Unavailable)))
}

///|
test "Journal current preserves the original configuration and first refusal" {
  let owner = [0]
  let route = [1]
  let configuration = [2]
  for stop in 0..<=4 {
    let calls : Array[Int32] = []
    let enter = fn(actual, original, stage) {
      calls.push(stage)
      if !physical_equal(actual, owner) || !physical_equal(original, route) {
        Err(-1)
      } else if stop == stage {
        Err(stop)
      } else {
        Ok(())
      }
    }
    let result = check_client_journal_current(
      owner,
      route,
      (actual, original) => enter(actual, original, 0),
      (actual, original) => enter(actual, original, 1),
      (actual, original) => enter(actual, original, 2).map(_ => configuration),
      (actual, original, observed) => {
        if !physical_equal(observed, configuration) {
          return Err(-1)
        }
        enter(actual, original, 3).map(_ => observed)
      },
    )
    if stop == 4 {
      let value = result.unwrap()
      assert_true(physical_equal(value, configuration))
      assert_eq(calls, [0, 1, 2, 3])
    } else {
      assert_eq(result, Err(stop))
      assert_eq(calls.length(), stop + 1)
      for index, call in calls {
        assert_eq(call, index)
      }
    }
  }
}

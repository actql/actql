///|
test "original Local Host returns its Read only after the Journal and Runtime close" {
  let pending = Ref(true)
  let order = []
  let close_journal = () => {
    order.push("journal")
    Ok(())
  }
  let close_runtime = () => {
    order.push("runtime")
    if pending.val {
      Err("close pending")
    } else {
      Ok(())
    }
  }
  let close_read = () => {
    order.push("read")
    Ok(())
  }
  assert_eq(
    close_original_local_host_in_order(close_journal, close_runtime, close_read),
    Err("close pending"),
  )
  assert_eq(order, ["journal", "runtime"])
  order.clear()
  pending.val = false
  assert_eq(
    close_original_local_host_in_order(close_journal, close_runtime, close_read),
    Ok(()),
  )
  assert_eq(order, ["journal", "runtime", "read"])
  order.clear()
  assert_eq(
    close_original_local_host(
      () => (None, None),
      () => None,
      None,
      _ => "unexpected close issue",
      return_read_children=close_read,
    ),
    Ok(()),
  )
  assert_eq(order, ["read"])
}

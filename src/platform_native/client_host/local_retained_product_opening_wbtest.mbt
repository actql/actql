///|
test "original Local Host returns its Read only after the Journal and Runtime close" {
  let pending = Ref(true)
  let order = []
  let close_journal = (_ : Unit) => {
    order.push("journal")
    Ok(())
  }
  let close_runtime = (_ : Unit) => {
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
    close_original_local_host(
      () => Some(()),
      close_journal,
      () => Some(()),
      close_runtime,
      close_read,
    ),
    Err("close pending"),
  )
  assert_eq(order, ["journal", "runtime"])
  order.clear()
  pending.val = false
  assert_eq(
    close_original_local_host(
      () => Some(()),
      close_journal,
      () => Some(()),
      close_runtime,
      close_read,
    ),
    Ok(()),
  )
  assert_eq(order, ["journal", "runtime", "read"])
  order.clear()
  assert_eq(
    close_original_local_host(
      () => None,
      close_journal,
      () => None,
      close_runtime,
      close_read,
    ),
    Ok(()),
  )
  assert_eq(order, ["read"])
}

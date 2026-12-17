///|
async test "saved Run wait rereads only after yielding and returns the next observation" {
  let original = client_saved_manifest_state
  let next = original.replace(old="\"revision\":4", new="\"revision\":5")
  let events : Array[String] = []
  let ports : ClientWaitPorts[String, Unit] = {
    interrupted: () => None,
    authorize: () => {
      events.push("authorize")
      Ok(true)
    },
    await_publication: () => {
      events.push("publication")
      Ok(())
    },
    await_change: () => {
      events.push("yield")
      Ok(())
    },
    observe_status: () => {
      let state = if events.last() == Some("yield") { next } else { original }
      events.push("observe")
      Ok(state)
    },
    state_wire: state => Ok(state),
  }
  guard client_wait_run(Ok(None), () => Ok(Some(4L)), ports) is Ok(state) else {
    fail("expected the next retained state")
  }
  assert_eq(state, next)
  assert_eq(events, ["authorize", "publication", "observe", "yield", "observe"])
}

///|
async test "saved Run wait stops before observing again when its timer is interrupted" {
  let observations = Ref(0)
  let ports : ClientWaitPorts[String, Unit] = {
    interrupted: () => None,
    authorize: () => Ok(true),
    await_publication: () => Ok(()),
    await_change: () => Err(WaitAborted),
    observe_status: () => {
      observations.val += 1
      Ok(client_saved_manifest_state)
    },
    state_wire: state => Ok(state),
  }
  assert_true(
    client_wait_run(Ok(None), () => Ok(Some(4L)), ports) is Err(WaitAborted),
  )
  assert_eq(observations.val, 1)
}

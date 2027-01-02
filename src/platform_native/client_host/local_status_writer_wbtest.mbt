///|
#cfg(target="js")
test "a missing owner is observed only under the adopted publication writer" {
  let (_, _, prepared) = source_policy_preparation()
  let port = @node_filesystem.node_local_filesystem()
  let busy = Ref(true)
  let held : Ref[Int32?] = Ref(None)
  let opens = Ref(0)
  let returns = Ref(0)
  let (capture, close, _, wire) = open_source_policy_https_test(prepared, filesystem={
    ..port,
    open_advisory_lock: Some((path, directory, _) => {
      if directory {
        return (port.open_read)(path)
      }
      opens.val += 1
      if busy.val {
        return Err(AdvisoryLockHeld)
      }
      (port.create_exclusive)(path, 0o600U).map(descriptor => {
        held.val = Some(descriptor)
        descriptor
      })
    }),
    close: descriptor => {
      (port.close)(descriptor).map(_ => {
        if held.val == Some(descriptor) {
          held.val = None
          returns.val += 1
        }
      })
    },
  })
  defer close()
  let rechecks = Ref(0)
  let observe = () => {
    capture
    .with_original_read(_ => {
      let authority = capture
        .admit_configured_https_run_read_in_original_read(
          "operator",
          @utf8.encode(wire),
        )
        .unwrap()
      capture.with_saved_run_start_observation(authority, (start, candidate) => {
        match start {
          ObserveSavedStart => {
            candidate(true)
            Ok(Ok(false))
          }
          ConfirmUnownedStart => {
            rechecks.val += 1
            Ok(Ok(held.val is Some(_)))
          }
        }
      })
    })
    .unwrap()
    .unwrap()
    .unwrap()
  }
  assert_false(observe())
  assert_eq(rechecks.val, 0)
  assert_eq(returns.val, 0)
  busy.val = false
  assert_true(observe())
  assert_eq(opens.val, 2)
  assert_eq(rechecks.val, 1)
  assert_eq(returns.val, 1)
  assert_true(held.val is None)
}

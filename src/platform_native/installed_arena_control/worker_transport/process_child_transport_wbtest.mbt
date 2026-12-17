///|
fn installed_child_stop_and_finish(
  fixture : InstalledProcessFixture,
  process : InstalledArenaProcess,
) -> Unit raise {
  restrict_process_transport(fixture.host, fixture.domain, process).unwrap()
  return_process_transport(fixture.host, fixture.domain, process).unwrap()
  for index = 0; index < 200 && process.stop is None; index = index + 1 {
    poll_process_stop(fixture.host, fixture.domain, process).unwrap() |> ignore
    if process.stop is None {
      assert_eq(process_test_sleep(1000), 0)
    }
  }
  assert_true(process.stop is Some(_))
  process.stop.unwrap().require_current(process.holder.unwrap()).unwrap()
  retire_stopped_process(fixture.host, fixture.domain, process).unwrap()
  assert_true(
    process.loan.is_returned() && fixture.domain.has_worker_backing_loan(),
  )
  installed_process_finish(fixture)
}

///|
test "installed child stop request retains the original region until separate typed stop and retirement" {
  let fixture = installed_process_fixture("installed-child-stop-request")
  let process = installed_process_prepare(
      fixture,
      fixture.descriptor,
      32L * page_bytes_ffi(),
    )
    .original_process()
    .unwrap()
  prepare_process_child(
    fixture.host,
    fixture.domain,
    process,
    "/bin/sh",
    ["-c", "read command"],
    [],
  ).unwrap()
  spawn_prepared_process_child(fixture.host, fixture.domain, process).unwrap()
  let frame = process.frame.unwrap()
  let reply = operate_installed_arena_process_reply(
    fixture.host,
    fixture.domain,
    process,
    12,
  )
  assert_eq(reply.operation_tag(), 12)
  assert_eq(reply.issue_family(), 0)
  assert_eq(reply.stop_request_observation(), 1)
  assert_eq(reply.transport_observation(), 1)
  assert_eq(reply.stop_observation(), 0)
  assert_true(physical_equal(reply.original_process().unwrap(), process))
  assert_true(physical_equal(frame, process.frame.unwrap()))
  assert_true(process.stop is None && process.region is Some(_))
  assert_false(
    process.loan.is_returned() ||
    process.holder_closed ||
    process.channel_retired,
  )
  assert_true(fixture.domain.has_worker_backing_loan())
  restrict_process_transport(fixture.host, fixture.domain, process).unwrap()
  return_process_transport(fixture.host, fixture.domain, process).unwrap()
  for index = 0; index < 200 && process.stop is None; index = index + 1 {
    poll_process_stop(fixture.host, fixture.domain, process).unwrap() |> ignore
    if process.stop is None {
      assert_eq(process_test_sleep(1000), 0)
    }
  }
  assert_true(process.stop is Some(_))
  let stopped_request = operate_installed_arena_process_reply(
    fixture.host,
    fixture.domain,
    process,
    12,
  )
  assert_eq(stopped_request.issue_family(), 0)
  assert_eq(stopped_request.stop_request_observation(), 0)
  assert_eq(stopped_request.stop_observation(), 0)
  assert_true(process.region is Some(_) && !process.loan.is_returned())
  retire_stopped_process(fixture.host, fixture.domain, process).unwrap()
  assert_true(
    process.loan.is_returned() && fixture.domain.has_worker_backing_loan(),
  )
  installed_process_finish(fixture)
  assert_true(
    request_process_child_stop(fixture.host, fixture.domain, process) is Err(_),
  )
}

///|
test "installed child stop request refuses unstarted and foreign originals without consuming their cleanup" {
  let fixture = installed_process_fixture("installed-child-stop-preflight")
  let process = installed_process_prepare(
      fixture,
      fixture.descriptor,
      32L * page_bytes_ffi(),
    )
    .original_process()
    .unwrap()
  let other = prepared_host(64L * page_bytes_ffi())
  assert_true(
    request_process_child_stop(other, fixture.domain, process)
    is Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal)),
    ),
  )
  assert_true(
    request_process_child_stop(fixture.host, fixture.domain, process)
    is Err(@bootstrap_worker.Process(@executor.InvalidConfiguration)),
  )
  assert_true(process.stop is None && process.region is Some(_))
  assert_false(process.closing || process.loan.is_returned())
  restrict_process_transport(fixture.host, fixture.domain, process).unwrap()
  return_process_transport(fixture.host, fixture.domain, process).unwrap()
  close_prepared_process(fixture.host, fixture.domain, process).unwrap()
  installed_process_finish(fixture)
  other.try_close().unwrap()
}

///|
test "installed child uses the original captured backing on FD4 and the original argv and selected environment" {
  let fixture = installed_process_fixture("installed-child-fd4")
  let process = installed_process_prepare(
      fixture,
      fixture.descriptor,
      32L * page_bytes_ffi(),
    )
    .original_process()
    .unwrap()
  let frame = process.frame.unwrap()
  let arguments = [
    "-c", "test -f /dev/fd/4 && test -r /dev/fd/4 && test -w /dev/fd/4 && test \"$LANG\" = C",
  ]
  let environment = [("LANG", "C")]
  prepare_process_child(
    fixture.host,
    fixture.domain,
    process,
    "/bin/sh",
    arguments,
    environment,
  ).unwrap()
  arguments[1] = "exit 9"
  environment[0] = ("LANG", "changed")
  spawn_prepared_process_child(fixture.host, fixture.domain, process).unwrap()
  assert_true(physical_equal(frame, process.frame.unwrap()))
  assert_eq(
    process.holder.unwrap().child().unwrap().wait(true).unwrap(),
    Some(@executor.Exited(0)),
  )
  assert_true(
    spawn_prepared_process_child(fixture.host, fixture.domain, process)
    is Err(_),
  )
  installed_child_stop_and_finish(fixture, process)
}

///|
test "installed child known failed spawn keeps its original descriptor snapshot for no-child cleanup and no relaunch" {
  let fixture = installed_process_fixture("installed-child-known-failure")
  let process = installed_process_prepare(
      fixture,
      fixture.descriptor,
      32L * page_bytes_ffi(),
    )
    .original_process()
    .unwrap()
  prepare_process_child(
    fixture.host,
    fixture.domain,
    process,
    fixture.path + "/absent",
    [],
    [],
  ).unwrap()
  assert_true(
    spawn_prepared_process_child(fixture.host, fixture.domain, process)
    is Err(@bootstrap_worker.Process(@executor.SpawnFailed)),
  )
  assert_true(
    process.holder.unwrap().child() is Err(@executor.InvalidConfiguration),
  )
  assert_true(process.stop is None && fixture.domain.has_worker_backing_loan())
  restrict_process_transport(fixture.host, fixture.domain, process).unwrap()
  return_process_transport(fixture.host, fixture.domain, process).unwrap()
  close_prepared_process(fixture.host, fixture.domain, process).unwrap()
  assert_true(process.loan.is_returned() && process.stop is None)
  assert_true(
    spawn_prepared_process_child(fixture.host, fixture.domain, process)
    is Err(_),
  )
  installed_process_finish(fixture)
}

///|
test "installed child foreign and duplicate environment refusals preserve the same original prepared owner" {
  let fixture = installed_process_fixture("installed-child-preflight")
  let process = installed_process_prepare(
      fixture,
      fixture.descriptor,
      32L * page_bytes_ffi(),
    )
    .original_process()
    .unwrap()
  let descriptor = process_backing_descriptor(
    fixture.host,
    fixture.domain,
    process,
  ).unwrap()
  let other = prepared_host(64L * page_bytes_ffi())
  assert_true(
    prepare_process_child(other, fixture.domain, process, "/bin/sh", [], [])
    is Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal)),
    ),
  )
  assert_true(
    prepare_process_child(
      fixture.host,
      fixture.domain,
      process,
      "/bin/sh",
      [],
      [("LANG", "C"), ("LANG", "other")],
    )
    is Err(@bootstrap_worker.Process(@executor.InvalidConfiguration)),
  )
  assert_false(process.closing || process.loan.is_returned())
  assert_eq(
    process_backing_descriptor(fixture.host, fixture.domain, process),
    Ok(descriptor),
  )
  process.holder.unwrap().require_prepared().unwrap()
  restrict_process_transport(fixture.host, fixture.domain, process).unwrap()
  return_process_transport(fixture.host, fixture.domain, process).unwrap()
  close_prepared_process(fixture.host, fixture.domain, process).unwrap()
  installed_process_finish(fixture)
  other.try_close().unwrap()
}

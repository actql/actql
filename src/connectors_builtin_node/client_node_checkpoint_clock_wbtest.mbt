///|
test "checkpoint recovery keeps the earlier deadline and retires after ready runs" {
  let instant : Ref[ClientNodeCheckpointInstant] = Ref({
    utc: "1970-01-01T00:00:00.000Z",
    wall_ms: 0.0,
  })
  let monotonic = Ref(0.0)
  let events = []
  let retirement_times : Array[String] = []
  let scheduled : Ref[(Double, () -> Unit)?] = Ref(None)
  let clock = client_new_node_checkpoint_clock({
    sample_wall: () => instant.val,
    monotonic_ms: () => monotonic.val,
    timer: (delay, run) => {
      scheduled.val = Some(
        (
          delay,
          () => {
            scheduled.val = None
            run()
          },
        ),
      )
      () => scheduled.val = None
    },
    retire_models: utc => {
      retirement_times.push(utc)
      events.push("retire")
      1000.0
    },
    recover_sources: () => events.push("sources"),
    recover_models: () => events.push("model"),
    model_lease_ms: () => 500.0,
    report_model_failure: _ => events.push("recovery failed"),
  })
  clock.client_schedule_node_run_recovery("run", 50.0, _ => {
    events.push("replaced")
  })
  clock.client_schedule_node_run_recovery("run", 20.0, _ => {
    events.push("run")
    clock.client_schedule_node_run_recovery("new", 20.0, _ => events.push("new"))
  })
  clock.client_schedule_node_run_recovery("run", 30.0, _ => {
    events.push("ignored")
  })
  clock.client_schedule_node_model_recovery(20.0)
  guard scheduled.val is Some((delay, _)) else {
    fail("expected the first deadline")
  }
  assert_eq(delay, 20.0)
  clock.client_start_node_checkpoint_clock()
  instant.val = { utc: "1970-01-01T00:00:00.020Z", wall_ms: 20.0, }
  monotonic.val = 20.0
  guard scheduled.val is Some((delay, run)) else {
    fail("expected the maintenance wake")
  }
  assert_eq(delay, 1.0)
  run()
  assert_eq(events, ["run", "model", "retire", "sources"])
  assert_eq(retirement_times, ["1970-01-01T00:00:00.020Z"])
  guard scheduled.val is Some((delay, run)) else {
    fail("expected a separate wake for work added within the tick")
  }
  assert_eq(delay, 1.0)
  run()
  assert_eq(events, ["run", "model", "retire", "sources", "new"])
  clock.client_stop_node_checkpoint_clock()
  clock.client_schedule_node_model_recovery(30.0)
  assert_true(scheduled.val is None)
  assert_true(clock.is_stopped())
}

///|
test "checkpoint retries keep the existing lease bounds and timer clamp" {
  assert_eq(client_node_checkpoint_retry_at(200.0, 500.0, 500.0), 800.0)
  assert_eq(client_node_checkpoint_retry_at(200.0, 500.0, 1500.0), 1600.0)
  let delays = []
  let clock = client_new_node_checkpoint_clock({
    sample_wall: () => { utc: "1970-01-01T00:00:00.000Z", wall_ms: 0.0, },
    monotonic_ms: () => 0.0,
    timer: (delay, _) => {
      delays.push(delay)
      () => ()
    },
    retire_models: _ => 1.0,
    recover_sources: () => (),
    recover_models: () => (),
    model_lease_ms: () => 500.0,
    report_model_failure: _ => (),
  })
  clock.client_schedule_node_model_recovery(3000000000.0)
  assert_eq(delays, [2147483647.0])
}

///|
test "failed Model recovery reuses the original lease and retry delay" {
  let instant : Ref[ClientNodeCheckpointInstant] = Ref({
    utc: "1970-01-01T00:00:00.000Z",
    wall_ms: 0.0,
  })
  let scheduled : Ref[(Double, () -> Unit)?] = Ref(None)
  let reads = Ref(0)
  let failures = Ref(0)
  let clock = client_new_node_checkpoint_clock({
    sample_wall: () => instant.val,
    monotonic_ms: () => 0.0,
    timer: (delay, run) => {
      scheduled.val = Some(
        (
          delay,
          () => {
            scheduled.val = None
            run()
          },
        ),
      )
      () => scheduled.val = None
    },
    retire_models: _ => 1.0,
    recover_sources: () => (),
    recover_models: () => {
      reads.val += 1
      if reads.val == 1 {
        @node_journal.abort_write(node_publication_coded_error("fixture"))
      }
    },
    model_lease_ms: () => 500.0,
    report_model_failure: _ => failures.val += 1,
  })
  clock.client_schedule_node_model_recovery(20.0)
  guard scheduled.val is Some((_, first)) else { fail("missing initial wake") }
  instant.val = { utc: "1970-01-01T00:00:00.020Z", wall_ms: 20.0, }
  first()
  assert_eq(reads.val, 1)
  assert_eq(failures.val, 1)
  guard scheduled.val is Some((delay, retry)) else { fail("missing retry") }
  assert_eq(delay, 600.0)
  instant.val = { utc: "1970-01-01T00:00:00.620Z", wall_ms: 620.0, }
  retry()
  assert_eq(reads.val, 2)
  assert_eq(failures.val, 1)
  assert_true(scheduled.val is None)
}

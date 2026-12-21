///|
async test "the original wait yields while Model owns the Read and waits for a newer revision" {
  let previous =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"succeeded","revision":7,"updated_at":"2026-10-17T00:00:00.000Z","next_action":{"kind":"none"},"result_available":false,"result_availability":{}}
  let next = previous.replace(old="\"revision\":7", new="\"revision\":8")
  let events : Array[String] = []
  let reads = Ref(0)
  let ports : NativeLocalStatusWatchPorts[Unit] = {
    read_original: () => {
      reads.val += 1
      events.push("read")
      if reads.val == 1 {
        Ok(None)
      } else {
        Ok(
          Some({
            wire: if reads.val == 2 {
              previous
            } else {
              next
            },
            original_checkpoint: false,
            cancellation_requested: false,
            journal_only: false,
          }),
        )
      }
    },
    current: () => true,
    pause_ms: interval => {
      assert_eq(interval, @host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS)
      events.push("pause")
      Ok(())
    },
    interrupted: () => None,
    progress: _ => {
      events.push("progress")
      Ok(true)
    },
  }
  guard watch_original_local_run_status(ports, Stable, since=Some(7L))
    is Ok(sample) else {
    fail("expected a newer saved Run revision")
  }
  assert_eq(sample.wire, next)
  assert_eq(events, ["read", "pause", "read", "progress", "pause", "read"])
}

///|
async test "the original wait observes publication before the physical stop revision" {
  let running =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"running","revision":6,"updated_at":"2026-10-17T00:00:00.000Z","next_action":{"kind":"none"},"result_available":false,"result_availability":{},"control":{"revision":1,"cancellation_requested":false,"physical_stop":"unknown"}}
  let published = running
    .replace(old="\"status\":\"running\"", new="\"status\":\"succeeded\"")
    .replace(old="\"revision\":6", new="\"revision\":7")
  let stopped = published
    .replace(old="\"revision\":7", new="\"revision\":8")
    .replace(old="\"revision\":1", new="\"revision\":2")
    .replace(
      old="\"physical_stop\":\"unknown\"",
      new="\"physical_stop\":\"confirmed\"",
    )
  let revisions = [running, published, published, stopped]
  let reads = Ref(0)
  let waits = Ref(0)
  let ports : NativeLocalStatusWatchPorts[Unit] = {
    read_original: () => {
      let wire = revisions[reads.val]
      reads.val += 1
      Ok(
        Some({
          wire,
          original_checkpoint: false,
          cancellation_requested: false,
          journal_only: false,
        }),
      )
    },
    current: () => true,
    pause_ms: _ => {
      waits.val += 1
      Ok(())
    },
    interrupted: () => None,
    progress: _ => Ok(true),
  }
  guard watch_original_local_run_status(ports, Final) is Ok(available) else {
    fail("expected the original published Run")
  }
  assert_eq(available.wire, published)
  assert_eq(waits.val, 1)
  guard watch_original_local_run_status(ports, Final, since=Some(7L))
    is Ok(confirmed) else {
    fail("expected the physical stop revision")
  }
  assert_eq(confirmed.wire, stopped)
  assert_eq(waits.val, 2)
}

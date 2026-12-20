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

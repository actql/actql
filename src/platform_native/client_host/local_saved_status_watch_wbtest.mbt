///|
test "a resumed Model needs a state, a next checkpoint or a returned stop" {
  let state =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"succeeded","revision":8}
  let waiting =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"waiting_checkpoint","revision":7}
  assert_eq(native_model_resume_observation(None, None), None)
  assert_eq(
    native_model_resume_observation(Some(ResumeState(state)), None),
    Some((state, false)),
  )
  assert_eq(
    native_model_resume_observation(Some(ResumeWaiting(waiting)), None),
    Some((waiting, true)),
  )
}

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

///|
async test "the original wait distinguishes timeout and cancellation after rereading the same revision" {
  let wire =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"succeeded","revision":7,"updated_at":"2026-10-17T00:00:00.000Z","next_action":{"kind":"none"},"result_available":false,"result_availability":{}}
  let sample : NativeLocalStatusWatchSample = {
    wire,
    original_checkpoint: false,
    cancellation_requested: false,
    journal_only: false,
  }
  for timed_out in [true, false] {
    let reads = Ref(0)
    let waits = []
    let ports : NativeLocalStatusWatchPorts[Unit] = {
      read_original: () => {
        reads.val += 1
        Ok(Some(sample))
      },
      current: () => true,
      pause_ms: interval => {
        waits.push(interval)
        Ok(())
      },
      interrupted: () => {
        if reads.val < 2 {
          None
        } else if timed_out {
          Some(TimedOut)
        } else {
          Some(Interrupted)
        }
      },
      progress: _ => Ok(true),
    }
    let observed = watch_original_local_run_status(
      ports,
      Stable,
      since=Some(7L),
    )
    assert_true(
      if timed_out {
        observed is Err(TimedOut)
      } else {
        observed is Err(Interrupted)
      },
    )
    assert_eq(reads.val, 2)
    assert_eq(waits, [100])
  }
}

///|
async test "the original wait gates the first read and only returns a saved failure after original read cleanup" {
  let wire =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"failed","revision":3,"updated_at":"2026-10-17T00:00:00.000Z","next_action":{"kind":"none"},"result_available":false,"result_availability":{},"control":{"revision":3,"cancellation_requested":false,"physical_stop":"confirmed"}}
  let failed : NativeLocalStatusWatchSample = {
    wire,
    original_checkpoint: false,
    cancellation_requested: false,
    journal_only: false,
  }
  let allowed = Ref(false)
  let reads = Ref(0)
  let pauses = Ref(0)
  let read : Ref[Result[NativeLocalStatusWatchSample?, String]] = Ref(
    Err("OriginalReadReturnPending"),
  )
  let ports : NativeLocalStatusWatchPorts[String] = {
    read_original: () => {
      reads.val += 1
      read.val
    },
    current: () => allowed.val,
    pause_ms: _ => {
      pauses.val += 1
      Err(WaitUnavailable)
    },
    interrupted: () => None,
    progress: _ => Ok(true),
  }
  assert_true(
    watch_original_local_run_status(ports, Final) is Err(AccessDenied),
  )
  assert_eq(reads.val, 0)
  assert_true(pauses.val == 0)
  allowed.val = true
  assert_true(
    watch_original_local_run_status(ports, Final)
    is Err(Callback("OriginalReadReturnPending")),
  )
  assert_eq(reads.val, 1)
  read.val = Ok(Some(failed))
  guard watch_original_local_run_status(ports, Final) is Ok(original) else {
    fail("expected the saved failure after confirmed read return")
  }
  assert_eq(original.wire, failed.wire)
  assert_eq(reads.val, 2)
  assert_eq(pauses.val, 0)
}

///|
async test "an interrupted original Read lends no state and schedules no further wait" {
  let returned = Ref(false)
  let ports : NativeLocalStatusWatchPorts[Unit] = {
    read_original: () => {
      returned.val = true
      Ok(
        Some({
          wire: "unpublished",
          original_checkpoint: false,
          cancellation_requested: false,
          journal_only: false,
        }),
      )
    },
    current: () => true,
    pause_ms: _ => abort("interrupted wait must not schedule a pause"),
    interrupted: () => if returned.val { Some(Interrupted) } else { None },
    progress: _ => abort("interrupted wait must not make progress"),
  }
  assert_true(watch_original_local_run_status(ports, Final) is Err(Interrupted))
  assert_true(returned.val)
}

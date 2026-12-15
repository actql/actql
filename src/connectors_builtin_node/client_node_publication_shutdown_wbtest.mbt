///|
extern "js" fn reject_checkpoint_cleanup_test(
  cause : @node_journal.HostError,
) -> @js_async.Promise[Unit] = "(cause) => Promise.reject(cause)"

///|
fn new_checkpoint_lifecycle_test_clock() -> ClientNodeCheckpointClock {
  client_new_node_checkpoint_clock({
    sample_wall: () => { utc: "1970-01-01T00:00:00.000Z", wall_ms: 0.0, },
    monotonic_ms: () => 0.0,
    timer: (_, _) => () => (),
    retire_models: _ => 1.0,
    recover_sources: () => (),
    recover_models: () => (),
    model_lease_ms: () => 500.0,
    report_model_failure: _ => (),
  })
}

///|
async test "shutdown drains the original work before retrying Source retirement" {
  let clock = new_checkpoint_lifecycle_test_clock()
  let sources = client_new_node_source_capture_retirements(true)
  let events = []
  let release = () => {
    events.push("retry source")
    @js_async.Promise::from_async(() => ())
  }
  let calls = Ref(0)
  let first = () => {
    calls.val += 1
    if calls.val == 1 {
      reject_checkpoint_cleanup_test(
        node_publication_coded_error("PublicationStoreCleanupPending"),
      )
    } else {
      release()
    }
  }
  let _ = sources.client_retire_node_source_capture("run", first, _ => ())
  let _ = sources.client_retire_node_source_capture("run", first, _ => ())
  assert_eq(calls.val, 1)
  let ports : ClientNodePublicationShutdownPorts = {
    stop_decisions: () => events.push("stop decisions"),
    stop_effect_retirement: () => events.push("stop retirement"),
    drain_dispatch: () => {
      @js_async.Promise::from_async(() => events.push("drain dispatch"))
    },
    drain_resumes: () => {
      @js_async.Promise::from_async(() => events.push("drain resumes"))
    },
    drain_effect_retirement: () => {
      @js_async.Promise::from_async(() => events.push("drain effects"))
    },
    stop_model_runtime: () => events.push("stop runtime"),
    authorization_cleanup_pending: () => false,
    close_reads_pending: () => {
      @js_async.Promise::from_async(() => {
        events.push("close reads")
        false
      })
    },
  }
  client_prepare_node_publication_shutdown(clock, sources, ports).wait()
  assert_true(clock.is_stopped())
  assert_eq(calls.val, 2)
  assert_eq(events, [
    "stop decisions", "stop retirement", "drain dispatch", "drain resumes", "retry source",
    "drain effects", "stop runtime", "close reads",
  ])
}

///|
async test "direct Model recovery carries the saved cursor and the existing scan limit" {
  let clock = new_checkpoint_lifecycle_test_clock()
  let reads = []
  let launched = []
  client_drive_node_direct_model_recovery(
    clock,
    17,
    (after, limit) => {
      reads.push((after, limit))
      if after == "" {
        { definitions: ["first"], next: Some("saved cursor"), }
      } else {
        { definitions: ["second"], next: Some("beyond cap"), }
      }
    },
    definition => @js_async.Promise::from_async(() => launched.push(definition)),
  ).wait()
  assert_eq(reads, [("", 16), ("saved cursor", 1)])
  assert_eq(launched, ["first", "second"])
}

///|
async test "Source recovery joins one scan and stops at the saved final page" {
  let clock = new_checkpoint_lifecycle_test_clock()
  let sources = client_new_node_source_capture_retirements(true)
  let reads = []
  let retired = []
  let retained = []
  let ports : ClientNodeSourceCaptureRecoveryPorts = {
    read_page: after => {
      reads.push(after)
      { run_ids: ["run", "other"], next: None, }
    },
    resolve_run: run_id => {
      if run_id == "run" {
        Some("definition")
      } else {
        None
      }
    },
    retire_run: definition => {
      @js_async.Promise::from_async(() => retired.push(definition))
    },
    report_page: _ => (),
    report_run: (_, _) => (),
    report_retirement: (_, _) => (),
    retain: operation => retained.push(operation),
  }
  sources.client_recover_node_source_capture_page(clock, ports)
  sources.client_recover_node_source_capture_page(clock, ports)
  assert_eq(retained.length(), 1)
  retained[0].wait()
  sources.client_recover_node_source_capture_page(clock, ports)
  assert_eq(reads, [""])
  assert_eq(retired, ["definition"])
}

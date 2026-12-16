///|
extern "js" fn approved_resume_fixture_pending(
  capture : (() -> Unit, (@node_journal.HostError) -> Unit) -> Unit,
) -> NodeApprovedResumeSettlement = "(capture) => new Promise((resolve, reject) => capture(resolve, reject))"

///|
fn approved_resume_fixture_awaitable(
  settlement : NodeApprovedResumeSettlement,
) -> @js_async.Promise[Unit] = "%identity"

///|
async test "approved Model resumes reserve one flight before a failed predecessor settles" {
  let owner = client_create_node_approved_resumes()
  let refusal = Ref(None)
  let finish = Ref(None)
  let old = approved_resume_fixture_pending((_, reject) => {
    refusal.val = Some(reject)
  })
  let execution = approved_resume_fixture_pending((resolve, _) => {
    finish.val = Some(resolve)
  })
  let starts = Ref(0)
  let pending = owner.client_retain_node_model_resume("run", () => old, () => {
    starts.val += 1
    execution
  })
  let duplicate = owner.client_retain_node_model_resume(
    "run",
    () => abort("duplicate predecessor"),
    () => abort("duplicate execution"),
  )
  assert_true(physical_equal(pending, duplicate))
  assert_eq(owner.client_node_approved_model_resume_completions().length(), 1)
  assert_eq(starts.val, 0)
  refusal.val.unwrap()(@node_journal.coded_error("OriginalDispatchFailed"))
  finish.val.unwrap()()
  approved_resume_fixture_awaitable(pending).wait()
  assert_eq(starts.val, 1)
  assert_eq(owner.client_node_approved_model_resume_completions().length(), 0)
}

///|
test "approved Model journal cut pauses renewal and retains its failure" {
  let flight = client_create_node_approved_model_flight()
  let renewals = Ref(0)
  let fail_renewal = Ref(false)
  let timer_tick = Ref(None)
  let refusal = @node_journal.coded_error("LeaseRenewalRefused")
  let order = []
  let reported_original = Ref(false)
  flight.client_start_node_approved_model_renewal(
    300L,
    () => {
      renewals.val += 1
      if fail_renewal.val {
        order.push("renew")
        approved_resume_fixture_refuse(refusal)
      }
    },
    (delay, tick) => {
      if delay != 100 {
        abort("the Model timer uses the existing renewal interval")
      }
      timer_tick.val = Some(tick)
      () => order.push("stop")
    },
    () => order.push("cancel"),
  )
  flight.client_assert_node_approved_model_current(
    Some("begin-model-journal-cut"),
    () => (),
    _ => abort("unexpected initial refusal"),
  )
  timer_tick.val.unwrap()()
  assert_eq(renewals.val, 1)
  flight.client_assert_node_approved_model_current(
    Some("end-model-journal-cut"),
    () => abort("closing the cut only releases it"),
    _ => abort("unexpected close refusal"),
  )
  fail_renewal.val = true
  timer_tick.val.unwrap()()
  flight.client_stop_node_approved_model_renewal()
  flight.client_assert_node_approved_model_current(
    None,
    () => abort("the prior failure takes precedence"),
    actual => {
      reported_original.val = physical_equal(actual, refusal)
      order.push("refused")
    },
  )
  assert_true(reported_original.val)
  assert_eq(order, ["renew", "stop", "cancel", "refused"])
}

///|
extern "js" fn approved_resume_fixture_refuse(
  value : @node_journal.HostError,
) -> Unit = "(value) => { throw value }"

///|
test "approved Model stop is finished until Effect owns the same flight" {
  let flight = client_create_node_approved_model_flight()
  let stopped = Ref(false)
  let finishes = Ref(0)
  let timer_stops = Ref(0)
  let finish = () => finishes.val += 1
  flight.client_start_node_approved_model_renewal(
    300L,
    () => abort("the test does not tick the timer"),
    (_, _) => () => timer_stops.val += 1,
    () => abort("handoff does not cancel"),
  )
  flight.client_begin_node_approved_model_dispatch(() => stopped.val)
  flight.client_observe_node_approved_model_stop(None, finish)
  assert_eq(finishes.val, 0)
  flight.client_record_node_approved_model_dispatch(
    Some("needs_reconciliation"),
  )
  flight.client_observe_node_approved_model_stop(None, finish)
  assert_eq(finishes.val, 1)
  flight.client_record_node_approved_model_dispatch(None)
  stopped.val = true
  flight.client_observe_node_approved_model_stop(None, finish)
  assert_eq(finishes.val, 2)
  flight.client_commit_node_approved_model_effect_handoff()
  flight.client_stop_node_approved_model_renewal()
  flight.client_observe_node_approved_model_stop(Some("cancelled"), finish)
  assert_eq(timer_stops.val, 1)
  assert_eq(finishes.val, 2)
}

///|
test "approved Effect retries preparation at the latest renewed lease expiry" {
  let lease = client_create_node_approved_effect_lease()
  let scheduled = []
  let retry = () => {
    lease.client_schedule_node_approved_effect_retry(false, () => false, at => {
      scheduled.push(at)
    })
  }
  retry()
  assert_eq(scheduled, [])
  let delay = Ref(0.0)
  lease.client_start_node_approved_effect_lease(2100L, 300L, actual => {
    delay.val = actual
  })
  assert_eq(delay.val, 100.0)
  retry()
  lease.client_renew_node_approved_effect_lease(
    () => 2450L,
    () => abort("valid renewal preserves its timer"),
    _ => abort("valid renewal does not report a failure"),
  )
  retry()
  lease.client_finish_node_approved_effect_preparation()
  retry()
  assert_eq(lease.client_node_approved_effect_lease_expiry(), 2450.0)
  assert_eq(scheduled, [2100.0, 2450.0])
}

///|
extern "js" fn approved_resume_fixture_refuse_renewal(
  value : @node_journal.HostError,
) -> Int64 = "(value) => { throw value }"

///|
test "approved Effect retains the last lease but never retries after renewal fails" {
  let lease = client_create_node_approved_effect_lease()
  let original = @node_journal.coded_error("LeaseRenewalRefused")
  let reported = Ref(false)
  let order = []
  lease.client_start_node_approved_effect_lease(900L, 200L, _ => ())
  lease.client_schedule_node_approved_effect_retry(
    true,
    () => abort("stopped work does not inspect the refusal"),
    _ => abort("stopped work cannot retry"),
  )
  lease.client_schedule_node_approved_effect_retry(false, () => true, _ => {
    abort("a refusal before sending cannot retry")
  })
  lease.client_renew_node_approved_effect_lease(
    () => approved_resume_fixture_refuse_renewal(original),
    () => order.push("stop"),
    cause => {
      reported.val = physical_equal(cause, original)
      order.push("report")
    },
  )
  lease.client_schedule_node_approved_effect_retry(
    false,
    () => abort("an ended lease cannot retry"),
    _ => abort("an ended lease cannot retry"),
  )
  assert_eq(lease.client_node_approved_effect_lease_expiry(), 900.0)
  assert_true(reported.val)
  assert_eq(order, ["stop", "report"])
}

///|
async test "approved Source Read renews before capture and resumes renewal after it settles" {
  let flight = client_create_node_approved_read_flight()
  let finish = Ref(None)
  let pending = approved_resume_fixture_pending((resolve, _) => {
    finish.val = Some(resolve)
  })
  let order = []
  client_start_node_approved_read_renewal("target", 300L, _ => {
    abort("a Target Read has no Source renewal timer")
  })
  client_start_node_approved_read_renewal("source", 300L, delay => {
    if delay != 100 {
      abort("the existing Source renewal interval is one third of the lease")
    }
    order.push("arm")
  })
  let capture = flight.client_with_node_approved_read_capture(
    () => order.push("renew before capture"),
    () => {
      order.push("capture")
      pending
    },
  )
  flight.client_tick_node_approved_read_renewal(
    () => abort("periodic renewal cannot cut into Source capture"),
    () => (),
  )
  finish.val.unwrap()()
  approved_resume_fixture_awaitable(capture).wait()
  flight.client_tick_node_approved_read_renewal(
    () => order.push("renew after capture"),
    () => (),
  )
  assert_eq(order, [
    "arm", "renew before capture", "capture", "renew after capture",
  ])
}

///|
test "approved Read keeps its workspace through retained cleanup and releases it only once" {
  let flight = client_create_node_approved_read_flight()
  let releases = Ref(0)
  let stops = Ref(0)
  let release = () => releases.val += 1
  assert_false(flight.client_node_approved_read_commit_timed_out())
  flight.client_mark_node_approved_read_commit_timeout()
  assert_true(flight.client_node_approved_read_commit_timed_out())
  flight.client_retain_node_approved_read_workspace()
  flight.client_finish_node_approved_read(() => stops.val += 1, release)
  assert_eq(stops.val, 1)
  assert_eq(releases.val, 0)
  flight.client_release_node_approved_read_after_cleanup(false, release)
  assert_eq(releases.val, 0)
  flight.client_release_node_approved_read_after_cleanup(true, release)
  flight.client_release_node_approved_read_after_cleanup(true, release)
  assert_eq(releases.val, 1)
  let rejected = client_create_node_approved_read_flight()
  rejected.client_finish_node_approved_read(() => (), release)
  rejected.client_finish_node_approved_read(() => (), release)
  assert_eq(releases.val, 2)
}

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
  let renew = () => renewals.val += 1
  let refusal = @node_journal.coded_error("LeaseRenewalRefused")
  let order = []
  let reported_original = Ref(false)
  flight.client_assert_node_approved_model_current(
    Some("begin-model-journal-cut"),
    () => (),
    renew,
    _ => abort("unexpected initial refusal"),
  )
  flight.client_tick_node_approved_model_renewal(renew, () => (), () => ())
  assert_eq(renewals.val, 1)
  flight.client_assert_node_approved_model_current(
    Some("end-model-journal-cut"),
    () => abort("closing the cut only releases it"),
    renew,
    _ => abort("unexpected close refusal"),
  )
  flight.client_tick_node_approved_model_renewal(
    () => {
      order.push("renew")
      approved_resume_fixture_refuse(refusal)
    },
    () => order.push("stop"),
    () => order.push("cancel"),
  )
  flight.client_assert_node_approved_model_current(
    None,
    () => abort("the prior failure takes precedence"),
    renew,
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
  let finish = () => finishes.val += 1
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
  flight.client_commit_node_approved_model_effect_handoff(() => ())
  flight.client_observe_node_approved_model_stop(Some("cancelled"), finish)
  assert_eq(finishes.val, 2)
}

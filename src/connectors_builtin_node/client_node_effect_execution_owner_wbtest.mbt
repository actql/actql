///|
extern "js" fn effect_execution_fixture_ref() -> NodeEffectResumeReference = "() => ({})"

///|
extern "js" fn effect_execution_fixture_prepare() -> NodeEffectResumePrepared = "() => ({})"

///|
extern "js" fn effect_execution_rejected_store(
  cause : @node_journal.HostError,
) -> @js_async.Promise[NodeEffectResumeReference] = "cause => { const result = Promise.reject(cause); result.catch(() => {}); return result; }"

///|
test "Effect execution retains the same content store promise and exact live material owner" {
  let owner = client_own_node_effect_execution()
  let calls = Ref(0)
  let refusal = @node_journal.coded_error("fixture Store unavailable")
  let open = () => {
    calls.val += 1
    effect_execution_rejected_store(refusal)
  }
  let first = client_borrow_node_effect_content_store(owner, open)
  let later = client_borrow_node_effect_content_store(owner, open)
  assert_true(physical_equal(first, later))
  assert_eq(calls.val, 1)
  let prepared = effect_execution_fixture_prepare()
  let other = effect_execution_fixture_prepare()
  let materials = effect_execution_fixture_ref()
  let capacity = effect_execution_fixture_ref()
  client_retain_node_effect_live_material(
    owner, prepared, "original-materials", materials, capacity,
  )
  let live = client_read_node_effect_live_material(owner, prepared)
  assert_eq(live.cid(), "original-materials")
  assert_true(physical_equal(live.material(), materials))
  assert_true(physical_equal(live.publication_capacity(), capacity))
  assert_true(client_read_node_effect_live_material(owner, other).absent())
}

///|
async test "Direct Effect execution never repeats a send after the original promise rejects" {
  let calls = []
  let run = client_own_node_effect_run(
    "original-run",
    () => calls.push("original-current"),
    () => calls.push("dispatch-current"),
  )
  let value = effect_execution_fixture_ref()
  let failed = @node_journal.coded_error("response unavailable after dispatch")
  let result = @node_journal.await_value(
    () => {
      client_run_node_direct_effect(run, {
        prepare: () => {
          calls.push("prepare")
          value
        },
        preparation_refusal: _ => false,
        observe_pre_effect_failure: () => panic(),
        retain_capture: () => {
          calls.push("retain")
          client_keep_node_effect_waiting_capture(run, value, value, 100)
        },
        publish_capture: (_, reserve) => {
          @js_async.Promise::from_async(() => {
            calls.push("capture")
            await_effect_restore_port(() => reserve(value)) |> ignore
            value
          })
        },
        reserve: (_, _) => {
          @js_async.Promise::from_async(() => {
            calls.push("reserve")
            value
          })
        },
        commit_prepared: (_, _) => {
          @js_async.Promise::from_async(() => {
            calls.push("commit")
            value
          })
        },
        acknowledge_resume: Some(() => calls.push("acknowledge")),
        apply: (_, _, _) => {
          client_assert_node_effect_run_current(run)
          calls.push("send")
          effect_execution_rejected_store(failed)
        },
        read_receipts: _ => panic(),
        publish_result: (_, _) => panic(),
        queue_source_retirement: () => panic(),
      })
    },
    cause => cause,
    @node_journal.coded_error("unexpected error"),
  )
  guard result is Err(original) else { fail("expected original send error") }
  assert_true(physical_equal(original, failed))
  assert_eq(calls, [
    "original-current", "prepare", "retain", "capture", "reserve", "commit", "acknowledge",
    "dispatch-current", "send",
  ])
}

///|
async test "Ordinary Effect formats the observed start and the existing one-day expiration before issue" {
  let start = 172800001.0
  let timestamps : Array[Double] = []
  let issued_times : Array[String] = []
  let result = @node_journal.await_value(
    () => {
      client_prepare_ordinary_node_effect(
        client_own_node_effect_execution(),
        effect_execution_fixture_prepare(),
        10,
        {
          compiler_available: true,
          current: () => true,
          compatible: _ => true,
          assert_owned: _ => (),
          prepare_model: _ => (),
          request_identity: _ => effect_execution_fixture_ref(),
          clock: () => start,
          format_timestamp: time => {
            timestamps.push(time)
            if time == start {
              "created"
            } else {
              "expires"
            }
          },
          issue: (_, _, created, expires) => {
            issued_times.push(created)
            issued_times.push(expires)
            effect_execution_fixture_ref()
          },
          has_model: _ => panic(),
          adopt_model: _ => panic(),
          issue_materials: _ => panic(),
          has_content: _ => panic(),
          prepare_definition: _ => panic(),
          prepare_content_definition: _ => panic(),
          read_managed: (_, _) => panic(),
          fund_candidate: () => panic(),
          start_current: (_, _) => panic(),
        },
      )
    },
    cause => cause,
    @node_journal.coded_error("unexpected Effect preparation failure"),
  )
  assert_true(result is Err(_))
  assert_eq(timestamps, [start, start + 86400000.0])
  assert_eq(issued_times, ["created", "expires"])
}

///|
extern "js" fn effect_execution_fixture_claims(
  capture : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "capture => capture.claims"

///|
async test "Effect review writes the original capture and receipt lookup returns the original entry" {
  let run = client_own_node_effect_run("original-run", () => (), () => ())
  let review = client_own_node_effect_review()
  let original = effect_execution_fixture_ref()
  let claims = effect_execution_fixture_ref()
  let stored = effect_execution_fixture_ref()
  let failure = @node_journal.coded_error("unexpected review failure")
  client_keep_node_effect_waiting_capture(run, claims, original, 100)
  client_hold_node_effect_review(
    run, review, "original-run", original, "continuation",
  )
  let result = @node_journal.await_value(
    () => {
      client_persist_node_effect_review(run, review, true, true, (
        continuation,
        evidence,
        capture,
      ) => {
        @js_async.Promise::from_async(() => {
          assert_eq(continuation, "continuation")
          assert_true(physical_equal(evidence, original))
          assert_true(
            physical_equal(effect_execution_fixture_claims(capture), claims),
          )
          stored
        })
      })
    },
    cause => cause,
    failure,
  )
  guard result is Ok(record) else { fail("expected stored review") }
  assert_true(physical_equal(record, stored))
  let heads = { entries: Map([]), }
  assert_true(client_read_node_effect_receipt_head(heads, "original").absent())
  client_keep_node_effect_receipt_heads(heads, [original], _ => "original")
  assert_true(
    physical_equal(
      client_read_node_effect_receipt_head(heads, "original"),
      original,
    ),
  )
}

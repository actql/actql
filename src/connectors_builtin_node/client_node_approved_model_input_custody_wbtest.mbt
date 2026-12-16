///|
fn test_approved_model_material(
  value : String,
) -> ClientNodeApprovedModelMaterial = "%identity"

///|
fn test_approved_model_input(
  value : String,
) -> ClientNodeDirectModelInputHandle = "%identity"

///|
fn test_approved_model_input_name(
  value : ClientNodeDirectModelInputHandle,
) -> String = "%identity"

///|
extern "js" fn test_approved_model_receipt_cid(
  receipt : ClientNodeDirectModelInputReceipt,
) -> String = "receipt => receipt.cid"

///|
async test "approved Model holds the fixed input while restoring and releasing the same sibling inputs" {
  let receipt : @publication_host.ClientModelCapturedInputReceipt = {
    owner_id: "model-run",
    cid: "active-content",
    run_id: "run",
    run_definition_cid: "definition",
  }
  let active = node_approved_model_fixed_host_input(
    b"fixed",
    node_approved_model_host_receipt(receipt),
    "checkpoint",
    "review",
    "inventory",
  )
  let restored : ClientNodeModelResumeInputs = {
    active_send_mask: [false, true],
    others: [
      {
        scope_cid: "first",
        receipt: { ..receipt, cid: "first-content", },
        body: b"first",
        send_mask: [true],
      },
      {
        scope_cid: "second",
        receipt: { ..receipt, cid: "second-content", },
        body: b"second",
        send_mask: [false],
      },
    ],
  }
  for mode in ["claim refused", "partial retention", "complete"] {
    let events = []
    let scopes : Ref[FixedArray[String]] = Ref([])
    let order_before_wait = Ref([])
    let original = @node_journal.type_error("second input refused")
    let other = @node_journal.type_error("missing rejection")
    let result = @node_journal.await_value(
      () => {
        let pending = run_node_approved_model_input_custody(active, {
          retain_active: _ => {
            events.push("retain active")
            test_approved_model_material("material")
          },
          restore_active: (_, mask) => {
            events.push(
              if mask[0] || !mask[1] {
                "wrong mask"
              } else {
                "restore fixed"
              },
            )
            test_approved_model_input("fixed")
          },
          retain_scope: (scope, receipt, body, mask) => {
            let cid = test_approved_model_receipt_cid(receipt)
            let bound = cid == scope + "-content" &&
              body == (if scope == "first" { b"first" } else { b"second" }) &&
              mask[0] == (scope == "first")
            events.push(if bound { "retain " + scope } else { "foreign input" })
            if scope == "second" && mode == "partial retention" {
              @node_journal.abort_write(original)
            }
            test_approved_model_input(scope)
          },
          run: (_, recovery) => {
            events.push("claim")
            if mode != "claim refused" {
              let ready = (recovery.restore)(restored)
              scopes.val = (ready.scopes)().map(test_approved_model_input_name)
              events.push("run " + test_approved_model_input_name(ready.fixed))
            }
            @js_async.Promise::from_async(() => restored_undefined())
          },
          stop_renewal: () => events.push("stop renewal"),
          release_active: _ => events.push("release active"),
          release_scope: handle => {
            events.push("release " + test_approved_model_input_name(handle))
          },
        })
        order_before_wait.val = [events[0], events[1]]
        pending
      },
      cause => cause,
      other,
    )
    assert_eq(order_before_wait.val, ["retain active", "claim"])
    match mode {
      "claim refused" => {
        assert_true(result is Ok(_))
        assert_eq(events, [
          "retain active", "claim", "stop renewal", "release active",
        ])
      }
      "partial retention" => {
        guard result is Err(cause) else { fail("the partial failure was lost") }
        assert_true(same_direct_model_failure(cause, original))
        assert_eq(events, [
          "retain active", "claim", "restore fixed", "retain first", "retain second",
          "stop renewal", "release active", "release first",
        ])
      }
      _ => {
        assert_true(result is Ok(_))
        assert_eq(scopes.val, ["fixed", "first", "second"])
        assert_eq(events, [
          "retain active", "claim", "restore fixed", "retain first", "retain second",
          "run fixed", "stop renewal", "release active", "release first", "release second",
        ])
      }
    }
  }
}

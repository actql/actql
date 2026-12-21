///|
extern "js" fn salesforce_discovery_test_dispatch() -> SalesforceDiscoveryDecision =
  #|() => ({ action: "dispatch" })

///|
extern "js" fn salesforce_discovery_test_preview() -> SalesforcePeekOutput =
  #|() => ({ observationCid: "preview", fields: ["Id"], rowsJson: "[]", limited: false })

///|
extern "js" fn salesforce_discovery_test_reply_kind(
  reply : SalesforceDiscoveryReply,
) -> String =
  #|reply => reply.kind

///|
extern "js" fn salesforce_discovery_test_refusal(
  reply : SalesforceDiscoveryReply,
) -> String =
  #|reply => reply.code

///|
async test "Salesforce preview checks visibility before acquisition and after physical read" {
  let visible = Ref(false)
  let revoke = Ref(false)
  let acquisitions = Ref(0)
  let previews = Ref(0)
  let run = async fn() {
    peek_salesforce_resource(
      "operator",
      "main",
      "Account",
      ["Id"],
      1,
      256,
      (_, _) => {
        @js_async.Promise::from_async(() => {
          acquisitions.val += 1
          salesforce_discovery_test_dispatch()
        })
      },
      _ => visible.val,
      (_, _, _, _, _) => {
        @js_async.Promise::from_async(() => {
          previews.val += 1
          if revoke.val {
            visible.val = false
          }
          salesforce_discovery_test_preview()
        })
      },
    )
  }

  assert_eq(salesforce_discovery_test_refusal(run()), "ResourcePeekDenied")
  assert_eq(acquisitions.val, 0)
  assert_eq(previews.val, 0)

  visible.val = true
  assert_eq(salesforce_discovery_test_reply_kind(run()), "reply")
  assert_eq(acquisitions.val, 1)
  assert_eq(previews.val, 1)

  revoke.val = true
  assert_eq(salesforce_discovery_test_refusal(run()), "ResourcePeekDenied")
  assert_eq(acquisitions.val, 2)
  assert_eq(previews.val, 2)
}

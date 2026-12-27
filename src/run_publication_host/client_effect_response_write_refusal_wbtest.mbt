///|
async test "Direct Effect does not lend a received response after its original Write is refused" {
  let (_, prepared, claim, _) = direct_effect_test_plan()
  let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
  rows[("client_runs", prepared.run_row.key)] = prepared.run_row
  direct_effect_test_commit(rows, prepared.write).unwrap()
  let committed : Ref[Map[(String, String), ClientJournalPhysicalRow]?] = Ref(
    None,
  )
  let owner : Ref[ClientDirectEffectLedgerPlan?] = Ref(None)
  let refused : Ref[ClientJournalPhysicalWritePlan?] = Ref(None)
  let read_borrowed = Ref(false)
  let constructed_while_borrowed = Ref(false)
  let trace : Array[String] = []
  let journal : ClientDirectEffectHttpJournal[String] = {
    commit_dispatch: (write, _) => {
      trace.push("dispatch committed")
      let result = direct_effect_test_commit(rows, write)
      committed.val = Some(rows.copy())
      result
    },
    with_response_read: observe => {
      trace.push("response Read borrowed")
      read_borrowed.val = true
      let plan = observe((table, key, _) => Ok(rows.get((table, key))))
      read_borrowed.val = false
      trace.push("response Read returned")
      plan
    },
    commit_observation: (original, next) => {
      if read_borrowed.val {
        abort("The response Write entered before the original Read returned")
      }
      trace.push("response Write refused")
      owner.val = Some(original)
      refused.val = Some(next.write)
      Err("response Write refused")
    },
    fund_dispatch: (_, _, _) => Ok(()),
    fund_observation: (_, _, _) => {
      if !read_borrowed.val {
        abort("The response construction lost its original Read")
      }
      constructed_while_borrowed.val = true
      Ok(())
    },
  }
  let body = b"{\"id\":\"original\"}"
  let use_cid = "sha256:" + "e".repeat(64)
  let send : ClientEffectHttpSend[String] = _ => {
    trace.push("sent original request")
    Ok({
      use_cid,
      response: { accepted: true, status: 200, headers: [], body, },
    })
  }
  assert_true(
    prepared.drive_http_row(claim, journal, send, 4096)
    is Err(DirectHttpJournal("response Write refused")),
  )
  assert_true(constructed_while_borrowed.val)
  assert_true(
    refused.val.unwrap().mutations
    .iter()
    .any(mutation => {
      mutation.target.namespace_name == "client_effect_response_bytes" &&
      mutation.body == body
    }),
  )
  assert_true(
    owner.val.unwrap().drive_http_row(claim, journal, send, 4096)
    is Err(DirectHttpDispatch(EffectDispatchNeedsReconciliation)),
  )
  let original = committed.val.unwrap()
  assert_eq(rows.length(), original.length())
  for key, saved in original {
    let retained = rows.get(key).unwrap()
    assert_eq((retained.revision, retained.body), (saved.revision, saved.body))
  }
  assert_eq(trace, [
    "dispatch committed", "sent original request", "response Read borrowed", "response Read returned",
    "response Write refused",
  ])
}

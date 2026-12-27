///|
async test "Direct Effect rejects another encoding of the original request before dispatch" {
  let original_cid = "sha256:" + @sha.text_hex("caf\u{00e9}").unwrap()
  let changed_cid = "sha256:" + @sha.text_hex("cafe\u{0301}").unwrap()
  let (_, prepared, claim, _) = direct_effect_test_plan(
    request_cid=original_cid,
  )
  let (_, _, changed, _) = direct_effect_test_plan(request_cid=changed_cid)
  assert_eq(changed.locator.cid, claim.locator.cid)
  assert_eq(changed.key.cid, claim.key.cid)
  let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
  rows[("client_runs", prepared.run_row.key)] = prepared.run_row
  direct_effect_test_commit(rows, prepared.write).unwrap()
  let before = rows.copy()
  let grants = Ref(0)
  let dispatches = Ref(0)
  let sends : Array[String] = []
  let observations = Ref(0)
  let journal : ClientDirectEffectHttpJournal[String] = {
    fund_dispatch: (_, _, _) => {
      grants.val += 1
      Ok(())
    },
    commit_dispatch: (write, _) => {
      dispatches.val += 1
      direct_effect_test_commit(rows, write)
    },
    with_response_read: _ => abort("The provider supplied no response"),
    commit_observation: (_, next) => {
      observations.val += 1
      direct_effect_test_commit(rows, next.write)
    },
    fund_observation: (_, _, _) => Ok(()),
  }
  let send : ClientEffectHttpSend[String] = entry => {
    sends.push(entry.canonical_request_cid)
    Err(@effect.PossiblySent("reply lost"))
  }
  assert_true(
    prepared.drive_http_row(changed, journal, send, 4096)
    is Err(DirectHttpDispatch(InvalidEffectDispatch)),
  )
  assert_eq((grants.val, dispatches.val, observations.val), (0, 0, 0))
  assert_eq(sends, [])
  assert_eq(rows.length(), before.length())
  for key, prior in before {
    let retained = rows.get(key).unwrap()
    assert_eq((retained.revision, retained.body), (prior.revision, prior.body))
  }
  assert_true(
    prepared.drive_http_row(claim, journal, send, 4096)
    is Ok(@effect.Acquired((_, DirectHttpUnknown(_)))),
  )
  assert_eq((grants.val, dispatches.val, observations.val), (1, 1, 1))
  assert_eq(sends, [original_cid])
}

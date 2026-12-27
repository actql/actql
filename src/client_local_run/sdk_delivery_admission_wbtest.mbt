///|
async test "saved Result delivery spends no grant use without an admitted opening Read" {
  let request : @host.ClientSavedResultReadRequest = {
    principal_id: "local-cli",
    purpose: "read",
    result_name: "answer",
    attempt_id: "sdk-unconfirmed-opening-read",
    format: "jsonl",
    chunk_bytes: 16,
    max_output_bytes: None,
    limits: { wire_bytes: 65536, nodes: 8192, depth: 64, },
  }
  let at = "2026-10-13T00:00:06.000Z"
  let clock : Ref[Result[String, String]] = Ref(Err("clock sample refused"))
  let read_count = Ref(0)
  let read_reply : Ref[
    Result[
      @host.ClientJournalReadReply[@host.ClientSavedResultOriginal[Unit], Unit],
      @host.ClientSavedResultReadIssue[String],
    ],
  ] = Ref(Err(SavedResultStorageFailure("Original Read return unconfirmed")))
  let journal : @host.ClientSavedResultJournal[Unit, Unit, Unit, String] = {
    read_original: plan => {
      assert_true(plan is ReadSavedResult(now) && now == at)
      read_count.val += 1
      read_reply.val
    },
    compare_exchange: (_, _) => {
      abort("The refused Read must not spend the grant")
    },
    read_attempt: (_, _, _) => {
      abort("The refused Read must not create an attempt")
    },
  }
  let material : @host.ClientSavedResultMaterialPort[Unit, String] = {
    open: (_, _, _) => abort("The refused Read must not open Result material"),
  }
  let sink : @host.ClientSavedResultSink[String] = {
    write: _ => abort("The refused Read must not deliver bytes"),
    finish: () => abort("The refused Read must not finish the delivery"),
  }
  async fn deliver() -> Result[
    @publication.ResultDeliveryCompletion[@publication.PublicationContract],
    @host.ClientSavedResultReadIssue[String],
  ] {
    @host.client_read_saved_result(
      request,
      journal,
      material,
      sink,
      { read: () => clock.val, },
      () => false,
    )
  }
  assert_true(deliver() is Err(SavedResultClockFailure("clock sample refused")))
  assert_eq(read_count.val, 0)
  clock.val = Ok(at)
  assert_true(
    deliver()
    is Err(SavedResultStorageFailure("Original Read return unconfirmed")),
  )
  read_reply.val = Err(SavedResultUnavailable)
  assert_true(deliver() is Err(SavedResultUnavailable))
  read_reply.val = Err(SavedResultAccessDenied)
  assert_true(deliver() is Err(SavedResultAccessDenied))
  read_reply.val = Ok({
    original: SavedResultWriteOriginal([]),
    stamp: Some(()),
  })
  assert_true(deliver() is Err(SavedResultOriginalMismatch))
  assert_eq(read_count.val, 4)
}

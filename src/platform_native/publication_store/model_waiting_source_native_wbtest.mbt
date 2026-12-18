///|
test "Whole Model source holdings restore each occurrence and its encrypted bytes" {
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let (store, authority, library, root) = native_payload_fixture(
    "model-waiting-source", 65536L,
  ).unwrap()
  let captures = [
    prepare_native_model_waiting_source_capture(b"first collected Source").unwrap(),
    prepare_native_model_waiting_source_capture(b"second collected Source").unwrap(),
  ]
  let checkpoint_cid = "sha256:" + "4".repeat(64)
  let mutations = store
    .with_write(write => {
      store.database.begin_immediate().unwrap()
      let mutations = []
      for index, capture in captures {
        let (target, reservation) = model_waiting_source_target(
          checkpoint_cid, index,
        )
        match
          store.stage_model_waiting_envelope(
            write,
            target,
            reservation,
            crypto,
            key,
            capture.aad,
            capture.body,
            @publication.SourceCapture,
          ) {
          Ok(mutation) => mutations.push(mutation)
          Err(issue) => {
            store.database.rollback().unwrap()
            return Err(issue)
          }
        }
      }
      store.database.commit().unwrap()
      Ok(mutations)
    })
    .unwrap()
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    captures[0].extent.to_int64() + captures[1].extent.to_int64(),
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  for index, capture in captures {
    let (target, reservation) = model_waiting_source_target(
      checkpoint_cid, index,
    )
    let read = aad => {
      reopened.with_read(rows => {
        read_model_waiting_envelope(
          rows,
          target,
          reservation,
          crypto,
          key,
          aad,
          @publication.SourceCapture,
          65536L,
          _ => true,
        )
      })
    }
    let (row, original) = read(capture.aad).unwrap()
    assert_eq(row.body, mutations[index].body)
    assert_true(row.body != capture.body)
    assert_eq(original, capture.body)
    assert_true(
      read(captures[1 - index].aad) is Err(PrivateEvidence(CipherRejected)),
    )
  }
  assert_true(reopened.close().unwrap())
  crypto.close_checked().unwrap()
}

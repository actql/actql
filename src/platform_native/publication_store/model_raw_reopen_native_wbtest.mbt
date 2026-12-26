///|
// Physical Store projections only. Neither descriptor grants a Model call.
// The two response CIDs were computed over the literal bytes with Node.
#cfg(target="native")
async test "another process checks the original Model Raw bytes and refuses substitutions without writing" {
  let wire =
    #|{"id":"original-response","model":"reported-model","choices":[{"index":0,"message":{"role":"assistant","content":"{\"risk\":\"low\"}"},"finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":2},"opaque":"é\r\n"}
  let samples = [
    (
      @utf8.encode(wire + "\r\n"),
      "sha256:0a5a95dd01f77374a9ce1050f7aff023309720108d7e56d2f7d9bad4e75150c4",
      231,
    ),
    (
      b"{\xc3(}", "sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08",
      4,
    ),
  ]
  let descriptor = "{\"http_status\":200}"
  let key = Bytes::makei(32, i => i.to_byte())
  let selection = (index, content, count) => {
    (
      native_payload_cid("original-model-receipt-\{index}"),
      native_payload_cid("original-model-cell-\{index}"),
      descriptor,
      content,
      count,
    )
  }
  let marker = "Model Raw contents and ciphertext unchanged"
  if @env.get_env_var("ACTQL_TEST_MODEL_RAW_REOPEN") is Some(root) {
    let library = @sqlite.load_library(
      @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
    ).unwrap()
    let crypto = @signature.load_library(
      @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
    ).unwrap()
    let authority = @env.get_env_var("ACTQL_TEST_MODEL_RAW_AUTHORITY").unwrap()
    let cold = open_store_owned_with_custody(
      StandaloneJournal(library),
      root,
      authority,
      65536L,
      8L,
      65536L,
      true,
    ).unwrap()
    let version = () => {
      cold.database.begin_deferred().unwrap()
      let observed = cold.database.read_data_version().unwrap()
      cold.database.rollback().unwrap()
      observed
    }
    let before = version()
    let mut total = 0L
    for index, (bytes, content, count) in samples {
      let original = selection(index, content, count)
      let (cid, holding, _, _, _) = original
      let row = cold.database.read("model_evidence_custody", holding).unwrap()
      assert_eq(row.revision, 0L)
      assert_eq(
        @sha.hex(row.body),
        @env.get_env_var("ACTQL_TEST_MODEL_RAW_ENVELOPE_\{index}").unwrap(),
      )
      total += row.body.length().to_int64()
      let verify = candidate => {
        cold
        .with_read(read => {
          cold.observe_entered_model_raw_extent(candidate, read)
        })
        .bind(pair => {
          cold.with_publication_read(read => {
            read.verify_original(pair.0, crypto, key)
          })
        })
      }
      let (other_cid, other_holding, _, _, _) = selection(
        1 - index,
        content,
        count,
      )
      assert_true(
        verify((other_cid, holding, descriptor, content, count))
        is Err(PrivateEvidence(CipherRejected)),
      )
      assert_true(
        verify((cid, other_holding, descriptor, content, count))
        is Err(RecoveryRequired),
      )
      assert_true(
        verify((cid, holding, "{\"http_status\":201}", content, count))
        is Err(StateCollision),
      )
      assert_true(
        verify((cid, holding, descriptor, samples[1 - index].1, count))
        is Err(DigestMismatch),
      )
      // 230 and 231 share the same Base64 width. The shorter malformed
      // response crosses an envelope size boundary instead.
      if count == 231 {
        assert_true(
          verify((cid, holding, descriptor, content, count - 1))
          is Err(DigestMismatch),
        )
      } else {
        assert_true(
          verify((cid, holding, descriptor, content, count - 1))
          is Err(RecoveryRequired),
        )
      }
      verify(original).unwrap()
      let plain = crypto
        .open_private_evidence(key, "model_raw_response", cid, row.body)
        .unwrap()
      assert_eq(plain, @utf8.encode(descriptor + "\n" + @base64.encode(bytes)))
      verify(original).unwrap()
    }
    let usage = cold.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (total, 2L))
    assert_eq(version(), before)
    assert_true(cold.close().unwrap())
    crypto.close_checked().unwrap()
    println(marker)
    return
  }

  let (store, authority, _, crypto, root) = raw_native_fixture(
    "model-raw-reopen",
  ).unwrap()
  let envelopes = []
  for index, (bytes, content, count) in samples {
    let owner = store
      .with_read(_ => {
        store.prepare_model_raw_payload_in_scope(
          selection(index, content, count),
          bytes,
          crypto,
          key,
        )
      })
      .unwrap()
    store.with_write(write => owner.persist(write)).unwrap()
    envelopes.push(@sha.hex(stored_private_receipt(owner)))
  }
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
  let child = @async.with_timeout(30000, () => {
    @process.run(
      @env.args()[0],
      ["model_raw_reopen_native_wbtest.mbt:0-1"],
      extra_env={
        "ACTQL_TEST_MODEL_RAW_REOPEN": root,
        "ACTQL_TEST_MODEL_RAW_AUTHORITY": authority,
        "ACTQL_TEST_MODEL_RAW_ENVELOPE_0": envelopes[0],
        "ACTQL_TEST_MODEL_RAW_ENVELOPE_1": envelopes[1],
      },
      stdout=Collect,
      stderr=Collect,
    )
  })
  let output = child.stdout_text()
  assert_eq(child.exit_code, 0, msg=output + child.stderr_text())
  assert_true(output.split("\n").any(line => line == marker), msg=output)
}

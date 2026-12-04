///|
#borrow(namespace_name)
extern "C" fn lose_insert_reply(
  namespace_name : Bytes,
  length : Int32,
  after : Int32,
) -> Unit = "actql_native_sqlite_test_lose_insert_reply"

///|
test "standard Native publication reconciles an index reply lost on either side of the write" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let library = @sqlite.load_library(library_path).unwrap()
  let namespace_name = @utf8.encode(
    @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
  )
  for after in [false, true] {
    let name = if after { "after-index" } else { "before-index" }
    let root = @filesystem.open_root(parent).unwrap()
    root.create_directory(name).unwrap() |> ignore
    root.close().unwrap()
    let path = parent + "/" + name
    let token = name + "-" + @env.now().to_string()
    let authority = publication_test_cid(token + "-store")
    let store = @store.open_store(library, path, authority, 1024L, 8L, 65536L).unwrap()
    let authorization = install_native_run_publication_authority(_ => true)
    let service = install_native_run_publication_service(
      store, authorization, 65536, 4096, 32,
    ).unwrap()
    let (evidence, intent, occurrence) = publication_test_fixture(
      store, authority, token,
    )
    let prepared = prepare_effect_free_run_publication_native(
      service,
      evidence.run_definition,
      evidence.definitions,
      intent,
      occurrence,
    ).unwrap()
    lose_insert_reply(
      namespace_name,
      namespace_name.length(),
      if after {
        1
      } else {
        0
      },
    )
    assert_true(
      publish_effect_free_run_native(service, evidence, intent, occurrence)
      is Err(
        Store(
          @store.Database(
            @sqlite.Physical("injected lost journal insert reply"),
          ),
        ),
      ),
    )
    assert_true(store.close().unwrap())

    let reopened = @store.open_existing_store(
      library, path, authority, 1024L, 8L, 65536L,
    ).unwrap()
    let retained = reopened
      .inspect_committed_publication(
        intent.namespace_id,
        intent.authority_scope_cid,
        @publication.publication_contract_identity(evidence.run_definition),
        65536,
        4096,
        32,
      )
      .unwrap()
    assert_eq(retained is Some(_), after)
    let resumed = install_native_run_publication_service(
      reopened, authorization, 65536, 4096, 32,
    ).unwrap()
    let replay = if after {
      { ..occurrence, fence_cid: "invalid", }
    } else {
      occurrence
    }
    let result = publish_effect_free_run_native(
      resumed, evidence, intent, replay,
    ).unwrap()
    assert_eq(result.committed, !after)
    assert_eq(result.idempotent, after)
    assert_eq(
      result.publication_attempt_cid,
      @publication.publication_contract_identity(prepared.publication_attempt()),
    )
    if retained is Some(index) {
      assert_eq(
        result.public_index_entry_cid,
        @publication.publication_contract_identity(index),
      )
    }
    assert_true(reopened.close().unwrap())
  }
}

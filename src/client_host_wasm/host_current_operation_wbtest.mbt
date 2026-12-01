///|
// Closed physical ports below isolate the production observation controller,
// not a real Python reader, Account grant, VM parent or normal distribution.
fn operation_current_fixture() -> (StoredHostCurrent, @buffers.BufferPool) {
  let account_wire = "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"local:operator\",\"entries\":[{\"entry_id\":\"files\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"local-files\"]},\"resource\":{\"all\":true},\"operation\":{\"all\":true},\"exclusions\":[]}]}"
  let body = b"{\"configuration_custody_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"device\":\"7\",\"inode\":\"9\",\"intent_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"version\":\"actql-native-local-journal-custody/0.1\"}"
  let pool = @buffers.open_pool(4096L, 2, 4096).unwrap()
  let slot = @buffers.reserve_output_buffer(pool, 1, 0L, () => true).unwrap()
  let record : StoredHostCurrent = {
    input: 1,
    borrow: Err(@buffers.InvalidPosition),
    slot,
    physical: 1,
    publication_ticket: 21,
    store: Ref(1),
    invoked: true,
    closing: false,
    output_closed: false,
    produced: false,
    account: Some(
      @authorization.admit_account_configuration_json(account_wire).unwrap(),
    ),
    account_original: Some(@utf8.encode(account_wire)),
    adoption_original: Some(body),
    generation: Some((7, 9)),
    principal: Some("operator"),
    connection: Some("local-files"),
    material: None,
    installation_handle: None,
    publication_physical: None,
    publication_authority_cid: None,
    read_operation: @host.client_journal_read_operation_idle(),
    journal_point_owner: None,
    journal_reader: None,
    installed_read: None,
    journal_data_read: None,
    saved_attachment: None,
    publication_point_owner: None,
    publication_read: None,
    original_adoption_row: None,
  }
  (record, pool)
}

///|
fn run_point_packet(mark : UInt64, returned : UInt64, writer : UInt64) -> Bytes {
  let words : FixedArray[UInt64] = [7UL, 9UL, mark, returned, writer]
  let wire : FixedArray[Byte] = FixedArray::make(40, 0)
  for ordinal in 0..<words.length() {
    for offset in 0..<8 {
      wire[8 * ordinal + offset] = (words[ordinal] >> (8 * offset)).to_byte()
    }
  }
  wire.unsafe_reinterpret_as_bytes()
}

///|
test "live SDK read marks stay bound to the original DB and unchanged writer" {
  let (scope, _) = operation_current_fixture()
  let (first, _) = sdk_live_run_physical_stamp(
    scope,
    10L,
    Some(run_point_packet(31UL, 0UL, 4UL)),
  ).unwrap()
  let (same, returned) = sdk_live_run_physical_stamp(
    scope,
    11L,
    Some(run_point_packet(31UL, 10UL, 4UL)),
  ).unwrap()
  assert_eq(returned, 10L)
  assert_true(first.same_original_data(same))
  let (peer, _) = sdk_live_run_physical_stamp(
    scope,
    12L,
    Some(run_point_packet(32UL, 10UL, 4UL)),
  ).unwrap()
  assert_false(first.same_original_data(peer))
  let (writer, _) = sdk_live_run_physical_stamp(
    scope,
    13L,
    Some(run_point_packet(32UL, 12UL, 5UL)),
  ).unwrap()
  assert_false(peer.same_original_data(writer))
  assert_true(
    sdk_live_run_physical_stamp(
      scope,
      14L,
      Some(run_point_packet(32UL, 13UL, 0xFFFFFFFFFFFFFFFFUL)),
    )
    is None,
  )
  assert_true(scope.journal_point_owner is None)
}

///|
test "one exact physical comparison still lets Common decide Account outcomes" {
  let (record, pool) = operation_current_fixture()
  let checks = Ref(0)
  let available = Ref(true)
  let observe = () => {
    host_current_observe_original(record, () => false, exact => {
      checks.val += 1
      guard exact.namespace_name == "client_local_adoption" &&
        exact.row.key == "adoption" &&
        exact.row.revision == 0L &&
        physical_equal(exact.row.body, record.adoption_original.unwrap()) else {
        abort("unexpected original adoption")
      }
      if available.val {
        Ok(())
      } else {
        Err(-41)
      }
    })
  }
  let material = @host.bind_client_local_adopted_host_material(
    record.store,
    observe,
  ).unwrap()
  record.material = Some(material)
  let row = record.original_adoption_row.unwrap()
  assert_eq(checks.val, 1)
  assert_true(
    @host.client_local_adopted_account_outcome(material, record.store, {
      principal: "operator",
      connection: "local-files",
      resource: "run",
      operation: "read",
    })
    is Ok(@authorization.Allow(_)),
  )
  assert_true(
    @host.client_local_adopted_account_outcome(material, record.store, {
      principal: "foreign",
      connection: "local-files",
      resource: "run",
      operation: "read",
    })
    is Ok(@authorization.Deny(_)),
  )
  assert_eq(checks.val, 3)
  available.val = false
  assert_true(
    @host.client_local_adopted_current_account(material, record.store)
    is Err(@host.Physical(-41)),
  )
  assert_eq(checks.val, 4)
  assert_true(physical_equal(record.original_adoption_row.unwrap(), row))
  @buffers.close_buffer(pool, record.slot).unwrap()
  @buffers.close_pool(pool).unwrap()
}

///|
test "failed first confirmation retains no observed adoption" {
  let (record, pool) = operation_current_fixture()
  assert_true(
    host_current_observe_original(record, () => false, _ => Err(-42))
    is Err(-42),
  )
  assert_true(record.original_adoption_row is None)
  assert_true(
    host_current_observe_original(record, () => true, _ => abort("closed"))
    is Err(-5),
  )
  @buffers.close_buffer(pool, record.slot).unwrap()
  @buffers.close_pool(pool).unwrap()
}

///|
test "current comparison refuses replaced or retired originals before returning to Common" {
  for field in 0..<15 {
    let (record, pool) = operation_current_fixture()
    let material = @host.bind_client_local_adopted_host_material(record.store, () => {
      host_current_observe_original(record, () => false, _ => Ok(()))
    }).unwrap()
    record.material = Some(material)
    let row = record.original_adoption_row.unwrap()
    let account_text = @utf8.decode(record.account_original.unwrap())
    let account_copy = @authorization.admit_account_configuration_json(
      account_text,
    ).unwrap()
    let original_copy = @utf8.encode(account_text)
    let adoption_copy = @utf8.encode(
      @utf8.decode(record.adoption_original.unwrap()),
    )
    let instance_closed = Ref(false)
    let result = host_current_observe_original(
      record,
      () => instance_closed.val,
      _ => {
        match field {
          0 => record.account = Some(account_copy)
          1 => record.account_original = Some(original_copy)
          2 => record.adoption_original = Some(adoption_copy)
          3 => record.generation = Some((7, 10))
          4 => record.original_adoption_row = None
          5 =>
            record.original_adoption_row = Some({
              key: row.key,
              revision: row.revision,
              body: row.body,
            })
          6 => record.store.val = 2
          7 => record.principal = Some("foreign")
          8 => record.connection = Some("foreign-files")
          9 => record.invoked = false
          10 => record.produced = true
          11 => record.closing = true
          12 => record.output_closed = true
          13 => record.material = None
          _ => instance_closed.val = true
        }
        Ok(())
      },
    )
    assert_true(result is Err(-41))
    @buffers.close_buffer(pool, record.slot).unwrap()
    @buffers.close_pool(pool).unwrap()
  }
}

///|
// Actual Common output/request/Sealed codec and complete observed commit.
// Device/inode and transition confirmations are typed fixture metadata, not
// physical File/Store/COMMIT or installed product evidence.
test "saved SDK Sealed record restores exact original request and committed binding" {
  let fixture = sdk_read_fixture(bound_scope=true, sealed_payload=true)
  defer (fixture.cleanup)()
  let source = sdk_saved_source(fixture).unwrap()
  let original = fixture.payload.unwrap()
  let wire = @payload.publication_payload_record_durable_json(original).unwrap()
  let payload_request = @payload.publication_payload_record_request(original)
  let key = @payload.publication_payload_material_identity(payload_request)
  let allocation_name = @payload.prepare_publication_payload_allocation_name(
    payload_request, 1L,
  )
  let directory : @payload.PublicationPayloadOwnership = {
    device: 70UL,
    inode: 71UL,
  }
  let allocation_bytes = @payload.encode_publication_payload_allocation(
    allocation_name,
    Some(directory),
  )
  let observed = []
  fn read(
    namespace_name : String,
    actual_key : String,
    extent : Int32,
  ) -> Result[@host.ClientJournalPhysicalRow?, String] {
    assert_eq(actual_key, key) catch {
      _ => return Err("foreign material")
    }
    observed.push((namespace_name, extent))
    if namespace_name == @payload.PUBLICATION_PAYLOAD_NAMESPACE {
      Ok(
        Some({
          key,
          revision: @payload.publication_payload_record_revision(original).to_int64(),
          body: @utf8.encode(wire),
        }),
      )
    } else {
      Ok(Some({ key, revision: 1L, body: allocation_bytes, }))
    }
  }
  let restored = observe_local_sdk_saved_payload_original(
    source,
    fixture.account,
    fixture.owner,
    fixture.view,
    "answer",
    key,
    65536,
    read,
  ).unwrap()
  let transport_extent = @payload.publication_payload_record_transport_bytes
  let restored_at_transport_limit = observe_local_sdk_saved_payload_original(
    source,
    fixture.account,
    fixture.owner,
    fixture.view,
    "answer",
    key,
    transport_extent,
    read,
  ).unwrap()
  let payload_namespace = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  assert_eq(observed, [
    (payload_namespace, 65536),
    (allocation_namespace, 65536),
    (payload_namespace, transport_extent),
    (allocation_namespace, transport_extent),
  ])
  assert_eq(
    @payload.publication_payload_record_durable_json(restored.record).unwrap(),
    wire,
  )
  assert_eq(
    restored.sealed_row.body,
    restored_at_transport_limit.sealed_row.body,
  )
  assert_eq(
    restored.allocation_row.body,
    restored_at_transport_limit.allocation_row.body,
  )
  assert_eq(restored.directory, directory)
  assert_eq(restored_at_transport_limit.directory, restored.directory)
  assert_eq(
    @publication.publication_contract_json(restored_at_transport_limit.binding),
    @publication.publication_contract_json(restored.binding),
  )
  assert_true(
    observe_local_sdk_saved_payload_original(
      source,
      fixture.account,
      fixture.owner,
      fixture.view,
      "answer",
      key,
      65536,
      (namespace_name, key, extent) => {
        if namespace_name == allocation_namespace {
          Ok(
            Some({
              key,
              revision: 1L,
              body: @payload.encode_publication_payload_allocation(
                allocation_name,
                None,
              ),
            }),
          )
        } else {
          read(namespace_name, key, extent)
        }
      },
    )
    is Err(InvalidPayloadAllocation),
  )
  assert_eq(
    @publication.publication_contract_json(restored.binding),
    @publication.publication_contract_json(
      fixture.owner.view_binding(fixture.view, 0).unwrap(),
    ),
  )
  assert_true(
    validate_local_sdk_saved_payload_record(
      source,
      account(Deny),
      fixture.owner,
      fixture.view,
      "answer",
      restored.record,
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    validate_local_sdk_saved_payload_record(
      source,
      fixture.account,
      fixture.owner,
      fixture.view,
      "foreign",
      restored.record,
    )
    is Err(_),
  )
}

///|
test "saved SDK record refuses foreign material request attempt state and bytes" {
  let fixture = sdk_read_fixture(bound_scope=true, sealed_payload=true)
  defer (fixture.cleanup)()
  let source = sdk_saved_source(fixture).unwrap()
  let original = fixture.payload.unwrap()
  let wire = @payload.publication_payload_record_durable_json(original).unwrap()
  let key = @payload.publication_payload_material_identity(
    @payload.publication_payload_record_request(original),
  )
  for
    bad in [
      wire.replace(
        old="8cd664de3db2ebc3a68f6507c3d786addcdaffc9393fea9ce94364129ba27a98",
        new="0".repeat(64),
      ),
      wire.replace(old="sealed", new="writing"),
      "{}",
    ] {
    let reads = Ref(0)
    let rejected : Result[
      LocalSDKObservedPayload[@publication.PublicationContract],
      LocalSDKPayloadOriginalIssue[String],
    ] = observe_local_sdk_saved_payload_original(
      source,
      fixture.account,
      fixture.owner,
      fixture.view,
      "answer",
      key,
      65536,
      (_, _, _) => {
        reads.val += 1
        let revision = @payload.publication_payload_record_revision(original).to_int64()
        Ok(Some({ key, revision, body: @utf8.encode(bad), }))
      },
    )
    assert_true(rejected is Err(InvalidSealedRecord(_)))
    assert_eq(reads.val, 1)
  }
  let request = prepare_local_preflight_payload_request(
    fixture.preflight,
    0,
    fixture.result,
    fixture.account,
    "sha256:" + "4".repeat(64),
    "sha256:" + "e".repeat(64),
    9L,
  ).unwrap()
  let foreign = @payload.prepare_publication_payload_record(request)
  assert_true(
    validate_local_sdk_saved_payload_record(
      source,
      fixture.account,
      fixture.owner,
      fixture.view,
      "answer",
      foreign,
    )
    is Err(InvalidOriginal),
  )
  let other = sdk_read_fixture(bound_scope=true, sealed_payload=true)
  defer (other.cleanup)()
  assert_true(
    validate_local_sdk_saved_payload_record(
      source,
      fixture.account,
      other.owner,
      other.view,
      "answer",
      fixture.payload.unwrap(),
    )
    is Err(InvalidOriginal),
  )
}

///|
test "saved payload row fences retain the first physical refusal and compare full bytes" {
  let row : @host.ClientJournalPhysicalRow = {
    key: "original",
    revision: 1L,
    body: b"abcd",
  }
  assert_true(
    match_local_sdk_payload_row(row, "allocation", (_, _, _) => {
      Err("original physical failure")
    })
    is Err(PayloadObservation("original physical failure")),
  )
  let requests = []
  let changed : Result[Unit, LocalSDKPayloadOriginalIssue[String]] = match_local_sdk_payload_row(
    row,
    "allocation",
    (namespace_name, key, extent) => {
      requests.push((namespace_name, key, extent))
      let changed = { ..row, body: b"abce", }
      Ok(Some(changed))
    },
  )
  assert_true(changed is Err(ChangedPayloadRow))
  assert_eq(requests, [("allocation", "original", 4)])
}

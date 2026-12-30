///|
// Reopen the exact START and terminal mutations emitted by the shared driver.
fn check_saved_delivery_originals(
  writes : Array[@host.ClientJournalPhysicalWritePlan],
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  receipt_wire : String,
) -> Unit raise {
  let rows : Map[(String, String), @host.ClientJournalPhysicalRow] = Map([])
  let install = (write : @host.ClientJournalPhysicalWritePlan) => {
    for change in write.mutations {
      let key = change.target.key
      rows[(change.target.namespace_name, key)] = {
        key,
        revision: change.successor_revision(),
        body: change.body,
      }
    }
  }
  let read : (String, String, Int32) -> Result[
    @host.ClientJournalPhysicalRow?,
    String,
  ] = (table, key, limit) => {
    let row = rows.get((table, key))
    if row is Some(actual) && actual.body.length() > limit {
      return Err("row limit")
    }
    Ok(row)
  }
  let key = @publication.publication_contract_identity(attempt)
  let load = () => {
    sdk_delivery_stored_contract("delivery_attempt", key, (table, key) => {
      read(table, key, 65536)
    })
  }
  assert_true(load() is Err(MissingOriginal))
  install(writes[0])
  let original = load().unwrap()
  assert_eq(
    @publication.publication_contract_json(original),
    @publication.publication_contract_json(attempt),
  )
  let contract_key = (@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key)
  let retained = rows[contract_key]
  rows[contract_key] = { ..retained, revision: 1L, }
  assert_true(load() is Err(ChangedOriginal))
  rows[contract_key] = retained
  let observe = () => observe_sdk_delivery_continuation(original, grant, read)
  let (streaming, receipt) = observe().unwrap()
  assert_true(receipt is None)
  let head_key = (@publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE, key)
  let head = rows[head_key]
  let record_key = (
    @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
    @publication.publication_contract_identity(streaming.unwrap()),
  )
  assert_eq(head.revision, 0L)
  assert_eq(rows[record_key].revision, 0L)
  assert_eq(rows[record_key].body, head.body)
  rows.remove(record_key)
  assert_true(observe() is Err(MissingOriginal))
  assert_true(
    @host.observe_client_publication_delivery_record(
      original,
      head,
      65536,
      8192,
      64,
      (_, _, _) => Err("inline observation requested an immutable row"),
    )
    is Ok((_, None)),
  )
  assert_true(
    observe_sdk_delivery_continuation(original, grant, (table, id, limit) => {
      if (table, id) == record_key {
        return Err("same original Read stopped")
      }
      read(table, id, limit)
    })
    is Err(Observation("same original Read stopped")),
  )
  rows[record_key] = { ..head, key: record_key.1, }
  rows.remove(head_key)
  assert_true(observe() is Err(MissingOriginal))
  rows[head_key] = head
  install(writes[1])
  let (record, receipt) = observe().unwrap()
  assert_true(record is Some(_))
  let receipt = receipt.unwrap()
  assert_eq(@publication.publication_contract_json(receipt), receipt_wire)
  rows.remove(
    (
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      @publication.publication_contract_identity(receipt),
    ),
  )
  assert_true(observe() is Err(MissingOriginal))
}

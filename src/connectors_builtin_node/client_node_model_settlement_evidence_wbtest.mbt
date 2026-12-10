///|
extern "js" fn model_evidence_capacity_test_rows() -> @node_journal.WriteRows =
  #|() => {
  #|  let usage = {bytes: 7n, objects: 1n, reservations: 1n};
  #|  let store = {reservations: 1n, records: null, payloadBytes: null};
  #|  return {
  #|    namespaceUsage: () => usage,
  #|    storeUsage: () => store,
  #|    replaceNamespaceUsage: (_, prior, next) => {
  #|      if (prior.bytes !== usage.bytes || prior.objects !== usage.objects ||
  #|          prior.reservations !== usage.reservations) throw new Error("Wrong original usage");
  #|      usage = next;
  #|    },
  #|    replaceStoreUsage: (_, prior, next) => {
  #|      if (prior.reservations !== store.reservations) throw new Error("Wrong original total");
  #|      store = next;
  #|    },
  #|  };
  #|}

///|
test "Node Model evidence reservation includes existing Raw bytes and objects" {
  for
    (raw_bytes, raw_objects, accepted) in [
      (73L, 2L, true),
      (74L, 2L, false),
      (73L, 3L, false),
    ] {
    let rows = model_evidence_capacity_test_rows()
    let mut capacity_reads = 0
    let storage = {
      key: Bytes::make(32, b'\x00'),
      max_record_bytes: 100,
      remaining_capacity: () => {
        capacity_reads += 1
        { bytes: 100L - raw_bytes, objects: 7L - raw_objects, }
      },
      fund: _ => true,
    }
    let mut funded = false
    let reserved = reserve_node_model_evidence(rows, storage, (20L, 4L), 100L, fund=() => {
      funded = true
      true
    })
    assert_eq(capacity_reads, 1)
    assert_eq(funded, accepted)
    if accepted {
      assert_true(reserved is Ok(_))
    } else {
      assert_true(reserved is Err(@model.Limit))
    }
    let usage = read_node_journal_capacity(rows, model_evidence_quota).unwrap()
    let retained = usage.in_namespace.unwrap()
    assert_eq(
      (retained.bytes, retained.objects, retained.count, usage.total),
      if accepted {
        (27L, 5L, 5L, 5L)
      } else {
        (7L, 1L, 1L, 1L)
      },
    )
  }
}

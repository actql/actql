///|
extern "js" fn model_evidence_test_files() -> ClientNodeModelEvidenceFiles = "() => null"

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
test "Checkpoint evidence reservation includes existing Raw bytes and objects" {
  for
    (raw_bytes, raw_objects, accepted) in [
      (73L, 2L, true),
      (74L, 2L, false),
      (73L, 3L, false),
    ] {
    let rows = model_evidence_capacity_test_rows()
    let mut capacity_reads = 0
    let storage = {
      files: model_evidence_test_files(),
      key: Bytes::make(32, b'\x00'),
      max_record_bytes: 100,
      remaining_capacity: () => {
        capacity_reads += 1
        { bytes: 100L - raw_bytes, objects: 7L - raw_objects, }
      },
      fund: _ => true,
    }
    let mut funded = false
    let reserved = reserve_node_checkpoint_evidence(
      rows,
      storage,
      (20L, 4L),
      100L,
      fund=() => {
        funded = true
        true
      },
    )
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

///|
extern "js" fn model_evidence_aggregate_test_rows(
  bytes : Int64,
  objects : Int64,
) -> @node_journal.WriteRows =
  #|(bytes, objects) => {
  #|  let reservation = {bytes, objects};
  #|  let usage = {bytes, objects, reservations: 1n};
  #|  return {
  #|    reservation: ({namespace, key}) => namespace === 'model_evidence_custody' && key === 'store' ? reservation : undefined,
  #|    namespaceUsage: (namespace) => {
  #|      if (namespace !== 'model_evidence_custody') throw new Error('Borrowed unrelated quota');
  #|      return usage;
  #|    },
  #|    storeUsage: () => ({reservations: 4096n, records: null, payloadBytes: null}),
  #|    replaceReservation: ({namespace, key}, prior, next) => {
  #|      if (namespace !== 'model_evidence_custody' || key !== 'store' ||
  #|          prior.bytes !== reservation.bytes || prior.objects !== reservation.objects) throw new Error('Wrong reservation');
  #|      reservation = next;
  #|    },
  #|    replaceNamespaceUsage: (namespace, prior, next) => {
  #|      if (namespace !== 'model_evidence_custody' || prior.bytes !== usage.bytes ||
  #|          prior.objects !== usage.objects || prior.reservations !== usage.reservations) throw new Error('Wrong usage');
  #|      usage = next;
  #|    },
  #|  };
  #|}

///|
extern "js" fn model_evidence_capacity_test_files(
  capacity : ClientNodePublicationCapacity,
) -> ClientNodeModelEvidenceFiles = "capacity => ({capacity})"

///|
test "Model files retain both installed capacity boundaries in one reservation" {
  let maximum_bytes = 536870912L
  let maximum_objects = 10000L
  let files = model_evidence_capacity_test_files({
    bytes: maximum_bytes,
    objects: maximum_objects,
  })
  for
    (bytes, objects, accepted) in [
      (1L, 1L, true),
      (2L, 1L, false),
      (1L, 2L, false),
    ] {
    let rows = model_evidence_aggregate_test_rows(
      maximum_bytes - 1L,
      maximum_objects - 1L,
    )
    let result = files.reserve(rows, (bytes, objects), 4096L)
    assert_eq(result is Ok(_), accepted)
    if !accepted {
      assert_true(result is Err(@model.Limit))
    }
    let usage = read_node_journal_capacity(rows, model_evidence_namespace).unwrap()
    let selected = usage.in_namespace.unwrap()
    assert_eq((selected.count, usage.total), (1L, 4096L))
    assert_eq(
      (selected.bytes, selected.objects),
      if accepted {
        (maximum_bytes, maximum_objects)
      } else {
        (maximum_bytes - 1L, maximum_objects - 1L)
      },
    )
  }
}

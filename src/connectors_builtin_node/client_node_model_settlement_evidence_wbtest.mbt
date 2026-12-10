///|
extern "js" fn model_evidence_test_files() -> ClientNodeModelEvidenceFiles = "() => null"

///|
test "original Model state opens the legacy envelope with the Checkpoint key" {
  let cid = "sha256:4ba69735ca53765ed6a709edb56c6ea236b7193a3b29a6b390c346f0f4340e4e"
  let wire = b"{\"version\":\"actql-private-publication-evidence/0.1\",\"nonce\":\"ERERERERERERERER\",\"tag\":\"xuK4L8XIeZAMMK8OAenveA==\",\"ciphertext\":\"Fpi+8AU=\"}"
  let extent = @publication.OriginalModelState
  let key = Bytes::make(32, b'\x1f')
  let aad = @publication.original_model_state_evidence_aad(cid).unwrap()
  assert_eq(open_node_private_evidence(wire, aad, key, extent), Some(b"state"))
  assert_true(
    @node_journal.attempt(() => {
      open_node_private_evidence(wire, aad, Bytes::make(32, b'\x20'), extent)
    })
    is Err(_),
  )
  let other_aad = @publication.private_evidence_aad("model_raw_response", cid).unwrap()
  assert_true(
    @node_journal.attempt(() => {
      open_node_private_evidence(wire, other_aad, key, extent)
    })
    is Err(_),
  )
}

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
extern "js" fn model_state_test_directory() -> String =
  #|() => process.getBuiltinModule('node:fs').mkdtempSync(process.getBuiltinModule('node:path').join(process.getBuiltinModule('node:os').tmpdir(), 'actql-model-state-files-'))

///|
extern "js" fn remove_model_state_test_directory(path : String) -> Unit =
  #|path => process.getBuiltinModule('node:fs').rmSync(path, {recursive: true, force: true})

///|
extern "js" fn unopened_model_state_test_journal() -> @node_journal.Journal =
  #|() => ({read() { throw new Error('A fresh Model state directory has no pending original to read'); }})

///|
test "original Model state shares the bounded file staging and rollback" {
  let parent = model_state_test_directory()
  defer remove_model_state_test_directory(parent)
  let files = client_bind_node_original_model_state_files(
    unopened_model_state_test_journal(),
    parent,
    4096L,
    21L,
  ).unwrap()
  let key = "sha256:" +
    "a".repeat(64) +
    ":sha256:" +
    "b".repeat(64) +
    ":sha256:" +
    "c".repeat(64)
  let name = files.layout.file_name(key).unwrap()
  assert_eq(files.layout.file_key(name), Some(key))
  assert_true(files.layout.file_name("sha256:" + "a".repeat(64)) is None)
  let publication_layout : ModelEvidenceFileLayout = PublicationEvidenceFiles
  assert_true(publication_layout.file_name(key) is None)
  assert_eq(
    files.layout.record_namespace(),
    @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
  )
  assert_eq(
    (files.capacity.bytes, files.capacity.objects),
    (1_073_741_824L, 100_000L),
  )
  let write = files.begin()
  let maximum = 4 * 1048576
  assert_true(write.stage(key, Bytes::make(maximum + 1, b'\x00')) is Err(_))
  assert_false(model_evidence_directory_exists(files.root))
  let body = Bytes::make(maximum, b'\x83')
  let body_ref = NodeModelEvidenceFileReference::decode(
    write.stage(key, body).unwrap(),
    maximum,
  ).unwrap()
  write.seal().unwrap()
  assert_true(files.read(key, body_ref) is Ok(saved) && saved == body)
  write.finish(DiscardUncommittedEvidenceFiles)
  assert_true(files.read(key, body_ref) is Err(_))
  assert_true(write.pending.is_empty())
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
  layout : ModelEvidenceFileLayout,
) -> ClientNodeModelEvidenceFiles = "(capacity, layout) => ({capacity, layout})"

///|
test "Model files retain both installed capacity boundaries in one reservation" {
  let maximum_bytes = 536870912L
  let maximum_objects = 10000L
  let files = model_evidence_capacity_test_files(
    { bytes: maximum_bytes, objects: maximum_objects, },
    PublicationEvidenceFiles,
  )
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

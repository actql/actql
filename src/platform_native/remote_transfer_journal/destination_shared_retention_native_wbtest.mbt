///|
#cfg(target="native")
test "two destination readers retain one charge for the original Store transfer" {
  guard destination_admission_fixture("shared-retention") is Some(f) else {
    return
  }
  let original = f.journal
  let peer = open_journal(f.library, f.path, 262144L, 1, 4096, 5L).unwrap()
  let charge = () => {
    let usage = peer.destination_capacity_usage().unwrap()
    (usage.reserved_bytes, usage.reserved_objects)
  }
  assert_eq(charge(), (5L, 1L))
  assert_true(
    peer
    .acquire_destination_reader(f.request, f.receipt, "second-reader")
    .unwrap(),
  )
  original.validate_destination_reader(f.request, f.receipt, "reader").unwrap()
  peer
  .validate_destination_reader(f.request, f.receipt, "second-reader")
  .unwrap()
  assert_eq(charge(), (5L, 1L))

  assert_true(
    original.release_destination_reader(f.request, f.receipt, "reader").unwrap(),
  )
  peer
  .validate_destination_reader(f.request, f.receipt, "second-reader")
  .unwrap()
  assert_true(
    peer.begin_destination_material_reclaim(f.request, f.receipt)
    is Err(MaterialInUse),
  )
  assert_eq(charge(), (5L, 1L))

  assert_true(
    peer
    .release_destination_reader(f.request, f.receipt, "second-reader")
    .unwrap(),
  )
  assert_eq(charge(), (5L, 1L))
  assert_true(
    original.begin_destination_material_reclaim(f.request, f.receipt).unwrap(),
  )
  assert_true(
    original
    .finish_destination_material_reclaim(f.request, f.receipt, true)
    .unwrap(),
  )
  assert_eq(charge(), (0L, 0L))
  assert_true(peer.close())
  assert_true(original.close())
}

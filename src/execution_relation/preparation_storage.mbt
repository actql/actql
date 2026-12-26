///|
/// Returned material and construction scratch have different lifetimes.
/// This inventory describes logical storage only. It neither authorizes a
/// reservation nor retires the owners of any existing input.
pub(all) struct PreparationStorage {
  retained : PreparationRepresentationUnits
  workspace : PreparationRepresentationUnits
}

///|
pub fn empty_preparation_units() -> PreparationRepresentationUnits {
  {
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
/// One owned String, without the input or the writer used to produce it.
pub fn preparation_string_units(
  utf16_units : Int64,
) -> PreparationRepresentationUnits {
  {
    ..empty_preparation_units(),
    record_headers: 1L,
    owned_utf16_units: utf16_units,
  }
}

///|
/// The storage units already include owned wire backing. Extra raw buffers
/// and unclassified value slots must be quoted via the full inventory.
pub fn preparation_storage_capacity(
  storage : PreparationStorage,
) -> ExecutionCapacity? {
  preparation_execution_capacity({
    retained: storage.retained,
    workspace: storage.workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// All parts can escape the constructor together.
pub fn preparation_retained_capacity(
  parts : Array[PreparationRepresentationUnits],
) -> ExecutionCapacity? {
  guard compose_preparation_representation(parts) is Some(retained) else {
    return None
  }
  preparation_storage_capacity({
    retained,
    workspace: empty_preparation_units(),
  })
}

///|
/// The caller keeps only the result. Every scratch owner may coexist with it.
pub fn preparation_workspace_capacity(
  retained : PreparationRepresentationUnits,
  workspace : Array[PreparationRepresentationUnits],
) -> ExecutionCapacity? {
  guard compose_preparation_representation(workspace) is Some(workspace) else {
    return None
  }
  preparation_storage_capacity({ retained, workspace, })
}

///|
/// Only for phases whose scratch owners have ended before the next phase.
/// Compare complete costs, so unrelated peaks in different dimensions do
/// not create a third, impossible workspace. Validate even smaller phases
/// and completed predecessors whose scratch can no longer overlap.
/// Each inner group lists the objects that may coexist during that phase.
/// Shared inputs stay live across the whole constructor, even when a
/// previous phase has finished. They are charged only once.
pub fn preparation_phase_capacity(
  retained : PreparationRepresentationUnits,
  phases : Array[Array[PreparationRepresentationUnits]],
  shared~ : PreparationRepresentationUnits = empty_preparation_units(),
  completed~ : Int32 = 0,
) -> ExecutionCapacity? {
  guard completed >= 0 &&
    completed <= phases.length() &&
    preparation_representation_cost(shared) is Some(shared_bytes) else {
    return None
  }
  let mut peak_bytes = 0L
  let mut peak = empty_preparation_units()
  for index, owners in phases {
    guard sum_preparation_units(owners) is Some(phase) &&
      preparation_representation_cost(phase) is Some(bytes) &&
      bytes <= 9223372036854775807L - shared_bytes else {
      return None
    }
    if index >= completed && bytes > peak_bytes {
      peak = phase
      peak_bytes = bytes
    }
  }
  preparation_workspace_capacity(retained, [shared, peak])
}

///|
/// Count simultaneous copies of the same construction before pricing.
/// Even an empty group must name a valid, nonnegative extent.
pub fn scale_preparation_units(
  units : PreparationRepresentationUnits,
  copies : Int64,
) -> PreparationRepresentationUnits? {
  guard @shape.scale_collection_construction_extent(
      {
        record_headers: units.record_headers,
        reference_slots: units.reference_slots,
        scalar_words: units.scalar_words,
      },
      copies,
    )
    is Some(body) &&
    units.owned_utf16_units >= 0L &&
    units.owned_wire_bytes >= 0L else {
    return None
  }
  if copies == 0L {
    return Some(empty_preparation_units())
  }
  guard checked_preparation_add_product(0L, units.owned_utf16_units, copies)
    is Some(text) &&
    checked_preparation_add_product(0L, units.owned_wire_bytes, copies)
    is Some(wire) else {
    return None
  }
  Some({
    ..preparation_collection_units(body),
    owned_utf16_units: text,
    owned_wire_bytes: wire,
  })
}

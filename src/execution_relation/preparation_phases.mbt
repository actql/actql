///|
/// Views of an existing checked quote. The caller proves which constructor
/// objects survive. No view releases a resource or permits peak reuse.
pub(all) enum PreparationCapacityProjection {
  RetainedOnly
  WorkspaceOnly
  PeakAsRetained
  PeakAsWorkspace
}

///|
pub fn project_preparation_capacity(
  quote : ExecutionCapacity,
  projection : PreparationCapacityProjection,
) -> ExecutionCapacity {
  let r = quote.retained_bytes
  let x = quote.execution_bytes
  match projection {
    RetainedOnly => { retained_bytes: r, execution_bytes: r, }
    WorkspaceOnly => { retained_bytes: 0L, execution_bytes: x - r, }
    PeakAsRetained => { retained_bytes: x, execution_bytes: x, }
    PeakAsWorkspace => { retained_bytes: 0L, execution_bytes: x, }
  }
}

///|
/// Mutually exclusive constructors. The largest escaped result need not be
/// the branch with the largest working set. An explicit result inventory
/// describes the objects that really escape synchronous constructors.
pub fn preparation_branch_capacity(
  branches : Array[ExecutionCapacity],
  outputs~ : Array[ExecutionCapacity]? = None,
) -> ExecutionCapacity? {
  let mut retained = 0L
  let mut peak = 0L
  for result in outputs.unwrap_or(branches) {
    retained = Int64::max(retained, result.retained_bytes)
  }
  for branch in branches {
    peak = Int64::max(peak, branch.execution_bytes)
  }
  execution_capacity(retained, peak)
}

///|
/// Complete peak and escaping subset of one construction. An output larger
/// than its claimed peak is an invalid quote.
pub fn preparation_closed_capacity(
  parts : Array[PreparationRepresentationUnits],
  retained : Array[PreparationRepresentationUnits],
  retained_bytes~ : Int64 = 0L,
) -> ExecutionCapacity? {
  guard preparation_retained_capacity(parts) is Some(peak) &&
    preparation_retained_capacity(retained) is Some(output) &&
    checked_preparation_add_product(output.retained_bytes, retained_bytes, 1L)
    is Some(held) else {
    return None
  }
  execution_capacity(held, peak.execution_bytes)
}

///|
/// Ordered construction. Each step starts after the preceding scratch
/// ends, while all earlier results remain reachable. Future results have
/// not yet been constructed.
pub fn preparation_sequence_capacity(
  phases : Array[ExecutionCapacity],
) -> ExecutionCapacity? {
  let mut retained = 0L
  let mut peak = 0L
  for phase in phases {
    guard checked_preparation_add_product(retained, phase.execution_bytes, 1L)
      is Some(live) else {
      return None
    }
    peak = Int64::max(peak, live)
    // A checked phase always includes its own retained output.
    retained += phase.retained_bytes
  }
  execution_capacity(retained, peak)
}

///|
/// Both outputs are covered throughout two disjoint workspaces. Require
/// the original simultaneous envelope to be representable before refining
/// its peak. Neither workspace is borrowed by the other.
pub fn preparation_shared_output_capacity(
  first : ExecutionCapacity,
  second : ExecutionCapacity,
) -> ExecutionCapacity? {
  guard add_execution_capacity(first, second) is Some(envelope) else {
    return None
  }
  let workspace = Int64::max(
    first.execution_bytes - first.retained_bytes,
    second.execution_bytes - second.retained_bytes,
  )
  execution_capacity(
    envelope.retained_bytes,
    envelope.retained_bytes + workspace,
  )
}

///|
/// Apply a fixed phase allowance to a later constructor only when the
/// original owner has proved non-overlap. All live prefix material must
/// still fit. An invalid proof leaves the whole per-item quote in place.
pub fn preparation_cofunded_capacity(
  fixed : ExecutionCapacity,
  prefix : PreparationRepresentationUnits,
  item : ExecutionCapacity,
) -> ExecutionCapacity {
  guard preparation_representation_cost(prefix) is Some(prefix) &&
    checked_preparation_add_product(prefix, fixed.retained_bytes, 1L)
    is Some(held) &&
    checked_preparation_add_product(
      held,
      item.execution_bytes - item.retained_bytes,
      1L,
    )
    is Some(peak) &&
    peak <= fixed.execution_bytes else {
    return item
  }
  project_preparation_capacity(item, RetainedOnly)
}

///|
// Both inventories were checked by their original constructors. For one
// shared working area, the largest text and record bounds may differ.
fn preparation_alternative_units(
  a : PreparationRepresentationUnits,
  b : PreparationRepresentationUnits,
) -> PreparationRepresentationUnits {
  {
    record_headers: Int64::max(a.record_headers, b.record_headers),
    reference_slots: Int64::max(a.reference_slots, b.reference_slots),
    scalar_words: Int64::max(a.scalar_words, b.scalar_words),
    owned_utf16_units: Int64::max(a.owned_utf16_units, b.owned_utf16_units),
    owned_wire_bytes: Int64::max(a.owned_wire_bytes, b.owned_wire_bytes),
  }
}

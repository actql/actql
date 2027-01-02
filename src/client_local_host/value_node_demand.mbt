///|
// This optional proof reads successful values' checked type, not value data.
// It borrows fields without copying them. Unbounded or opaque shapes preserve
// the general policy. Original compilation depth and proof work bound frames;
// no new acceptance limit, compiler or graph traversal is introduced.
fn client_local_value_node_proof_depth() -> Int32 {
  @publication_host.client_standard_program_preparation_limits().checking.compilation.values.depth
}

///|
// Input-dependent recursive frames belong to this original Plan constructor,
// not the fixed VM baseline. Each live contract level retains the borrowed
// contract/work/shape/field, pending result and reference-owner getter frames:
// four option headers, ten references and fourteen scalar/control slots. Include
// the last depth-refused child, plus the root/schema and text-proof controls.
fn client_local_json_contract_proof_scratch_bytes() -> Int64? {
  let levels = client_local_value_node_proof_depth().to_int64() + 2L
  @execution.preparation_representation_cost({
    record_headers: 4L * levels,
    reference_slots: 10L * levels,
    scalar_words: 14L * levels,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn client_local_value_node_proof_scratch_bytes() -> Int64? {
  // The SAME bounded expression-slot visitor can retain one collector array.
  // Each slot includes its original consumer/filter/optional ordinal carriers
  // (at most5H7R6W); allow two backing references per possible array entry.
  // Its collector/returned record/current borrowed getter use the fixed tail.
  // Successive original sequences are inspected synchronously, not coheld.
  let slots = client_local_scalar_text_proof_slots().to_int64()
  // One coheld optional-schema callback/frame, five original Carrier/schema
  // references and two captured-suffix/Event control bits. Borrowed getters
  // construct no schema, field array, text or retained proof certificate.
  guard @execution.preparation_representation_cost({
      record_headers: 5L * slots + 7L,
      reference_slots: 10L * slots + 17L,
      // Original inventory accumulator, callee flat-kind accumulator and
      // the coheld returned schema tuple each add one Boolean word.
      scalar_words: 8L * slots + 18L + 3L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(original) &&
    client_local_json_contract_proof_scratch_bytes() is Some(contracts) &&
    @execution.checked_preparation_add_product(original, contracts, 1L)
    is Some(original) &&
    client_local_closed_carrier_proof_scratch_bytes() is Some(carrier) else {
    return None
  }
  @execution.checked_preparation_add_product(original, carrier, 1L)
}

///|
// The optional retained text-proof carrier remains alongside the same Plan.
// These are representation units, not additional admission/work allowances.
fn client_local_value_node_proof_retained_bytes() -> Int64? {
  @execution.preparation_representation_cost({
    record_headers: 2L,
    // Two original coheld optional weighted scalars plus the independent
    // immutable Carrier-mode bit; retain both existing proof inventories.
    // Include the Plan’s reference to its original Content proof.
    reference_slots: 6L,
    // The same original schema inventory retains its flat-JSON-leaf bit.
    scalar_words: 8L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn client_local_json_schema_nodes(
  schema : @schema.Schema,
  max_work : Int32,
  depth : Int32,
  content~ : (@contract.Contract, Int32)? = None,
) -> (Int64, Int32, Bool)? {
  // The outer inventory already charged every root field. Only additional
  // nested contracts spend its remaining work; this is not Ledger work or a
  // physical refund. Keep the old leaf proof's exact exhausted-work behavior.
  let roots = @schema.field_count(schema)
  if max_work < 0 || roots > 2147483647 - max_work {
    return None
  }
  let work = @admitted.ContractValueNodeWork::new(max_work + roots)
  let mut nodes = 1L
  let mut flat = true
  for index in 0..<@schema.field_count(schema) {
    guard @schema.field_at(schema, index) is Some(field) else { return None }
    let original = @schema.field_contract(field)
    flat = flat && @execution.json_leaf_representation_contract(original)
    let child = match content {
      Some((contract, nodes)) if physical_equal(original, contract) &&
        @schema.field_reference_name(field) == "content" &&
        depth >= 0 &&
        work.spend(1) => Some(nodes.to_int64())
      _ => @admitted.contract_value_node_bound(original, work, depth)
    }
    guard child is Some(child) && nodes <= 2147483647L - child else {
      return None
    }
    nodes += child
  }
  Some((nodes, max_work - work.remaining(), flat))
}

///|
/// Same-original node demand only: this does not prove numeric wire length,
/// remove text admission, or permit a different Program/Result inventory.
priv struct ClientLocalValueNodeDemand {
  original : ClientLocalSchemaProofInventory
  rows : Int32
  nodes : Int32
  // Once-computed optional checked Decimal text proof; never recomputed by a
  // Plan getter or promoted to an operation/physical admission.
  text_bound : Int32?
}

///|
fn client_local_value_node_demand(
  original : ClientLocalSchemaProofInventory,
  rows : Int32,
) -> ClientLocalValueNodeDemand? {
  match client_local_inventory_nodes(original, rows) {
    Some(nodes) => Some({ original, rows, nodes, text_bound: None, })
    None => None
  }
}

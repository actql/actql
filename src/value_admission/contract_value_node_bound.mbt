///|
/// Remaining checked contract visits shared by the fields of one proof.
struct ContractValueNodeWork {
  mut visits : Int32
}

///|
pub fn ContractValueNodeWork::new(visits : Int32) -> Self {
  { visits, }
}

///|
pub fn ContractValueNodeWork::remaining(self : Self) -> Int32 {
  self.visits
}

///|
/// Spend checked proof work, including work used by a refused visit.
pub fn ContractValueNodeWork::spend(self : Self, visits : Int32) -> Bool {
  if visits < 0 || visits > self.visits {
    return false
  }
  self.visits -= visits
  true
}

///|
/// Maximum admitted JSON nodes from the original closed value contract.
/// Text, traversal and physical allocation remain independently bounded.
pub fn contract_value_node_bound(
  contract : @contract.Contract,
  work : ContractValueNodeWork,
  depth : Int32,
) -> Int64? {
  if depth < 0 || !work.spend(1) {
    return None
  }
  match contract.shape {
    @contract.Number | @contract.Boolean | @contract.Text(_) => Some(1L)
    @contract.Vector(dimensions~) => {
      guard dimensions >= 0.0 &&
        dimensions < 2147483647.0 &&
        dimensions.to_int().to_double() == dimensions else {
        return None
      }
      Some(1L + dimensions.to_int().to_int64())
    }
    // Decimal admission and wire emission each use one successful value node.
    // This is NOT the text-free Number/Boolean proof: the existing256-byte
    // node envelope retains the Decimal record/coefficient; decoded input,
    // wire, CAST and aggregate workspace keep their independent old bounds.
    @contract.Decimal(..) => Some(1L)
    // The admitted Signed64 is one original Int64 value, and its canonical
    // wire is a decimal String. Retain the independent text/wire envelopes;
    // this never enters the Number/Boolean or text-free scalar proof.
    @contract.Signed64 => Some(1L)
    // Opaque Resource values are not scalar JSON nodes. The SAME reference
    // owner bounds its admitted closed scalar envelope, including the object.
    // Content remains unbounded; no reference/issuer/current is consulted.
    @contract.ResourceRef(_) =>
      reference_contract_value_node_bound(contract).map(Int32::to_int64)
    @contract.Array(item, max_items~) => {
      guard max_items is Some(count) && count >= 0L else { return None }
      if count == 0L {
        return Some(1L)
      }
      guard contract_value_node_bound(item, work, depth - 1) is Some(nodes) &&
        count <= (2147483647L - 1L) / nodes else {
        return None
      }
      Some(1L + count * nodes)
    }
    @contract.Object(fields) => {
      let mut nodes = 1L
      for index in 0..<@contract.field_count(fields) {
        guard @contract.field_at(fields, index) is Some(field) &&
          contract_value_node_bound(field.contract, work, depth - 1)
          is Some(child) &&
          nodes <= 2147483647L - child else {
          return None
        }
        nodes += child
      }
      Some(nodes)
    }
    _ => None
  }
}

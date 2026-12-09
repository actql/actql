///|
// Actual declared operation coordinates only, without names, CIDs or mutable
// authority. The optional private probe output is transient on lookup keys;
// stored keys always retain None. It is excluded from equality and hashing.
priv struct ClientEffectOperationCoordinate {
  member_index : Int32
  per_row : Bool
  operation_index : Int32
  row_index : Int32
  lookup_probes : Ref[Int64]?
}

///|
impl Eq for ClientEffectOperationCoordinate with fn equal(a, b) {
  record_effect_operation_lookup_probe(
    if a.lookup_probes is Some(_) {
      a.lookup_probes
    } else {
      b.lookup_probes
    },
  )
  a.member_index == b.member_index &&
  a.per_row == b.per_row &&
  a.operation_index == b.operation_index &&
  a.row_index == b.row_index
}

///|
impl Hash for ClientEffectOperationCoordinate with fn hash_combine(self, hasher) {
  record_effect_operation_lookup_probe(self.lookup_probes)
  hasher.combine(self.member_index)
  hasher.combine(self.per_row)
  hasher.combine(self.operation_index)
  hasher.combine(self.row_index)
}

///|
// A synchronous quantity/lifetime selection on the SAME control reservation.
// Only the closed Ledger family has separately funded nested codecs. Fixed
// constructors cannot borrow that seam, including Ledger opening itself.
priv enum ClientEffectControlConstructorFrame {
  Fixed(Int64, ClientInstalledEffectOperationBorrow?)
  Ledger(Int64)
  // Sequential history arrays end inside the same outer constructor. Keep
  // their largest actual peak separately from the coheld original base.
  LedgerHistory(Int64, Int64)
}

///|
// The existing Run control slot retains its SAME original capacity token and
// the coordinate-to-stable-slot index. This is not a cleanup or Resource owner.
// Spent coordinates outlive body retirement without retaining the heavy view.
priv struct ClientEffectOperationControls {
  reservation : @resources.CapacityReservation
  coordinates : Map[ClientEffectOperationCoordinate, Int32]
  construction_deferred : Bool
  mut construction_active : Bool
  // Some selects one original synchronous constructor's scratch. A request
  // projection also retains its SAME completed child, not a new permission.
  // Every output stays charged; None keeps the complete generic frame.
  mut constructor_frame : ClientEffectControlConstructorFrame?
  mut ledger_codec_active : Bool
  mut ledger_codec_workspace : Int64
  mut ledger_codec_retained : Int64
  // Returned native constructor DATA remains charged through caller adoption
  // and failure. Only this existing control owner's retirement returns it.
  mut native_output_retained : Int64
  // Runtime inventory belongs to this Run, never the reusable immutable Plan.
  mut captured_rows : Int32?
  mut captured_children : Int32?
  // One same-Run Preview input; its existing producer retains wire storage.
  mut host_input : (String, @execution.ExecutionCapacity)?
  // Dependency DATA remains with this SAME control reservation. The input
  // pin is an original generation identity, not a second reader or owner.
  dependency_static : Map[
    String,
    (@checked.CheckedLocalDependencyBody, @encode.EncodingConstructionGeometry),
  ]
  mut dependency_group : (Int32, Int32)?
  mut dependency_inventory : @publication.CapturedEffectDependencyInventory?
  mut dependency_inventory_geometry : @encode.EncodingConstructionGeometry?
  mut dependency_work : @resources.PreparationPhaseWorkContinuation64?
  mut dependency_capture_slots : Int32?
  mut dependency_capture : @publication.CapturedRunIssuancePreparation?
  mut dependency_started : Bool
  mut dependency_pin_admission : @strategy.CapturedEffectPinAdmission?
  mut dependency_inputs : @strategy.CapturedEffectInputs?
  mut dependency_capacity : @execution.ExecutionCapacity?
}

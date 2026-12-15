///|
pub(all) struct NodeModelRecoveryMaterialFence {
  host_current : () -> Unit
  producer_current : () -> Bool
  original_current : () -> Unit
  refuse : (String) -> Unit
  remember_failure : (@node_journal.HostError) -> Unit
}

///|
fn NodeModelRecoveryMaterialFence::confirm(self : Self) -> Unit {
  (self.host_current)()
  if !(self.producer_current)() {
    (self.refuse)("ForeignInstalledSourceProducer")
    return
  }
  (self.original_current)()
  if !(self.producer_current)() {
    (self.refuse)("ForeignInstalledSourceProducer")
  }
}

///|
pub(all) struct NodeModelRecoveryReservation {
  has_original : () -> Bool
  producer_finished : () -> Bool
  preparing : () -> Bool
  adopting : () -> Bool
  has_wire : Bool
  select_reservation : () -> Bool
  reserve : () -> Unit
}

///|
#export_name("clientReserveNodeModelRecoveryMaterials")
pub fn client_reserve_node_model_recovery_materials(
  reservation : NodeModelRecoveryReservation,
  fence : NodeModelRecoveryMaterialFence,
) -> Unit {
  if !(reservation.has_original)() ||
    (reservation.producer_finished)() ||
    (reservation.preparing)() ||
    (reservation.adopting)() ||
    !reservation.has_wire {
    (fence.refuse)("ForeignInstalledSourceProducer")
    return
  }
  if !(reservation.select_reservation)() {
    (fence.refuse)("NodeManagedRunRuntimeUnavailable")
    return
  }
  if @node_journal.attempt(() => {
      (reservation.reserve)()
      fence.confirm()
    })
    is Err(cause) {
    (fence.remember_failure)(cause)
    @node_journal.abort_write(cause)
  }
}

///|
#external
pub type NodeRestoredModelMaterialOriginal

///|
pub(all) struct NodeModelRecoveryRestoration {
  prior_failure : () -> Unit
  original_available : () -> Bool
  restored : () -> Bool
  same_request : () -> Bool
  same_definition : () -> Bool
  has_constructor : Bool
  reserve_original : (Int32, (Int32) -> String, Int32) -> Unit
  material_wire : () -> String
  policy_wire : () -> String
  definition_wire : () -> String
  retain_original : () -> Unit
  set_preparing : (Bool) -> Unit
  construct : () -> NodeRestoredModelMaterialOriginal
  restored_definition_matches : (NodeRestoredModelMaterialOriginal) -> Bool
  retain_restored : (NodeRestoredModelMaterialOriginal) -> Unit
}

///|
#export_name("clientRestoreNodeModelMaterialsOriginal")
pub fn client_restore_node_model_materials_original(
  restoration : NodeModelRecoveryRestoration,
  fence : NodeModelRecoveryMaterialFence,
) -> NodeRestoredModelMaterialOriginal {
  (restoration.prior_failure)()
  if !(restoration.original_available)() ||
    (restoration.restored)() ||
    !(restoration.same_definition)() ||
    !(restoration.same_request)() ||
    !restoration.has_constructor {
    (fence.refuse)("ForeignInstalledSourceProducer")
    panic()
  }
  // Reserve the original material, result policy and definition, with the
  // same four containers covering the material and its retained aliases.
  (restoration.reserve_original)(
    3,
    index => {
      match index {
        0 => (restoration.material_wire)()
        1 => (restoration.policy_wire)()
        _ => (restoration.definition_wire)()
      }
    },
    4,
  )
  (restoration.retain_original)()
  (restoration.set_preparing)(true)
  let result = @node_journal.attempt(() => {
    let restored = (restoration.construct)()
    if !(restoration.restored_definition_matches)(restored) {
      (fence.refuse)("ForeignInstalledSourceProducer")
    }
    (restoration.retain_restored)(restored)
    fence.confirm()
    restored
  })
  if result is Err(cause) {
    (fence.remember_failure)(cause)
  }
  (restoration.set_preparing)(false)
  match result {
    Ok(restored) => restored
    Err(cause) => {
      @node_journal.abort_write(cause)
      panic()
    }
  }
}

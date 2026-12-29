///|
pub fn inventory_probe_ledger_remaining(
  owner : ClientInstalledManagedRun,
) -> (Int64, Int64) {
  guard owner.ledger is Some(ledger) else { return (-1L, -1L) }
  let limits = @resources.ledger_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  (
    limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes,
    limits.execution_bytes - usage.reserved_execution_bytes,
  )
}

///|
#cfg(target="native")
#borrow(bytes)
extern "C" fn inventory_decision_native(bytes : Bytes, length : Int32) -> Unit = "actql_inventory_diagnostic_only"

///|
#cfg(target="native")
pub fn inventory_decision_probe(event : Json) -> Unit {
  let bytes = @utf8.encode(
    "ACTQL_EFFECT_INVENTORY_DIAGNOSTIC " + event.stringify() + "\n",
  )
  inventory_decision_native(bytes, bytes.length())
}

///|
#cfg(target="js")
extern "js" fn inventory_decision_js(wire : String) -> Unit =
  #|(wire) => { Object.freeze({actqlInventoryDiagnostic:wire}); }

///|
#cfg(target="js")
pub fn inventory_decision_probe(event : Json) -> Unit {
  inventory_decision_js(event.stringify())
}

///|
#cfg(not(any(target="native", target="js")))
pub fn inventory_decision_probe(_event : Json) -> Unit {
  ()
}

///|
extern "C" fn reconciliation_sleep(microseconds : UInt32) -> Int32 = "usleep"

///|
fn physical_reconciliation_wait() -> Unit {
  ignore(reconciliation_sleep(50000U))
}

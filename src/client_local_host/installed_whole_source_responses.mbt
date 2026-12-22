///|
/// Exact transport charges for a single admitted Whole Source RowRun.
pub struct InstalledWholeSourceResponses {
  priv run : @row_source_host.RowRun
  priv mut charge : @row_source_host.RowPageCharge?
}

///|
pub fn InstalledWholeSourceResponses::new(
  run : @row_source_host.RowRun,
) -> InstalledWholeSourceResponses {
  { run, charge: None, }
}

///|
pub fn InstalledWholeSourceResponses::has_charge(self : Self) -> Bool {
  self.charge is Some(_)
}

///|
pub fn InstalledWholeSourceResponses::consume_observation(
  self : Self,
) -> Result[Unit, @row_source_host.RowHostIssue] {
  match self.charge {
    None => Ok(())
    Some(charge) =>
      @row_source_host.consume_row_run_observation_charge(self.run, charge).map(_ => {
          self.charge = None
        },
      )
  }
}

///|
pub fn InstalledWholeSourceResponses::meter(
  self : Self,
  bytes : Int64,
) -> Result[Unit, @row_source_host.RowHostIssue] {
  self
  .consume_observation()
  .bind(_ => {
    @row_source_host.charge_native_row_input_response(self.run, bytes).map(charge => {
      self.charge = Some(charge)
    })
  })
}

///|
pub fn[T] InstalledWholeSourceResponses::accept(
  self : Self,
  receive : (@row_source_host.RowPageCharge) -> Result[
    T,
    @row_source_host.RowHostIssue,
  ],
) -> Result[T, @row_source_host.RowHostIssue] {
  guard self.charge is Some(charge) else { return Err(InvalidState) }
  receive(charge).map(value => {
    self.charge = None
    value
  })
}

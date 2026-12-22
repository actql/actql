///|
/// Exact transport charges for a single admitted Whole Source RowRun.
pub struct InstalledWholeSourceResponses {
  priv run : @row_source_host.RowRun
  priv borrow : @row_source_host.RowRunResponseBorrow
  priv mut charge : @row_source_host.RowPageCharge?
}

///|
pub fn InstalledWholeSourceResponses::open(
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  stopped : () -> Bool,
) -> Result[InstalledWholeSourceResponses, @row_source_host.RowHostIssue] {
  @row_source_host.borrow_row_input_run_responses(run, acquisition).bind(borrow => {
    @row_source_host.bind_row_run_response_borrow_cleanup(borrow, stopped).map(_ => {
      run,
      borrow,
      charge: None,
    })
  })
}

///|
pub fn InstalledWholeSourceResponses::start(
  self : Self,
) -> Result[Unit, @row_source_host.RowHostIssue] {
  @row_source_host.begin_row_run_response_attempt(self.borrow)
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

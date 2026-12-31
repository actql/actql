///|
/// The original reservation and any retained output have one owner through
/// settlement, issuer close, and physical release acknowledgement.
priv struct DuckDBAcquisitionPhysical[Capture, Observation, Detail] {
  ledger : @resources.Ledger
  reservation : @resources.Reservation
  retained_bytes : Int64
  cleanup_execution_bytes : Int64
  release_confirmed : () -> Bool
  detail : Detail
  mut settled : Bool
  mut closed : Bool
  mut holding : @resources.Holding?
  mut capture : Capture?
  mut source : @query.CapturedInputSource?
  mut observation : Observation?
  mut dag : (@strategy.CapturedDAG, Int32)?
}

///|
fn[C, O, D] DuckDBAcquisitionPhysical::settle(
  self : DuckDBAcquisitionPhysical[C, O, D],
  confirmed : Bool,
) -> Unit raise NodeHostFailure {
  if self.settled {
    return
  }
  let result = if confirmed {
    @resources.settle_execution_reservation(
      self.ledger,
      self.reservation,
      remaining_execution=if self.closed {
        0L
      } else {
        self.cleanup_execution_bytes
      },
    )
  } else {
    @resources.mark_cleanup_pending(self.ledger, self.reservation)
  }
  match result {
    Ok(_) =>
      if confirmed {
        self.settled = true
        self.refresh()
      }
    Err(issue) => raise Physical(issue)
  }
}

///|
fn[C, O, D] DuckDBAcquisitionPhysical::retain_captured_task(
  self : DuckDBAcquisitionPhysical[C, O, D],
  dag : @strategy.CapturedDAG,
  task : Int32,
  observation : O,
) -> Unit raise NodeHostFailure {
  guard !self.closed &&
    self.dag is None &&
    self.holding is Some(holding) &&
    self.source is Some(source) &&
    self.observation is Some(expected) &&
    physical_equal(expected, observation) &&
    physical_equal(self.ledger, @strategy.captured_dag_ledger(dag)) &&
    @strategy.captured_task_source_matches(dag, task, source) else {
    raise Physical(InvalidCharge)
  }
  match
    @strategy.retain_captured_task_allocation(dag, task, holding, release_confirmed=fn() {
      // A closed DAG cannot release a holding the issuer still exposes.
      self.closed && (self.release_confirmed)()
    }) {
    Ok(_) => {
      self.dag = Some((dag, task))
      self.holding = None
    }
    Err(issue) => raise Physical(issue)
  }
}

///|
fn[C, O, D] DuckDBAcquisitionPhysical::close(
  self : DuckDBAcquisitionPhysical[C, O, D],
) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  self.capture = None
  self.source = None
  self.observation = None
  if self.dag is Some((dag, task)) {
    @strategy.close_captured_task_output(dag, task)
  }
}

///|
fn[C, O, D] DuckDBAcquisitionPhysical::refresh(
  self : DuckDBAcquisitionPhysical[C, O, D],
) -> Unit {
  guard self.closed else { return }
  if self.dag is Some((dag, _)) {
    @strategy.refresh_captured_retention(dag)
  }
  if !self.settled || !(self.release_confirmed)() {
    if @resources.reservation_open(self.reservation) {
      @resources.mark_cleanup_pending(self.ledger, self.reservation) |> ignore
    }
    return
  }
  if self.holding is Some(holding) {
    @resources.release_allocation(self.ledger, holding) |> ignore
    self.holding = None
  }
  if @resources.reservation_open(self.reservation) {
    @resources.settle_reservation(self.ledger, self.reservation) |> ignore
  }
}

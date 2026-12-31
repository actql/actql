///|
priv struct ResidentPendingSources {
  inputs : Array[ResidentPhysicalSourceInput]
  occurrence : String
  authorize_source : (String) -> Bool
  effect : @host.PreparedClientEffectRun?
  opened : Array[ResidentOpenedSourceInput]
  mut acquiring : Int32?
  mut failed : (() -> Bool)?
}

///|
fn ResidentPendingSources::close(self : Self) -> Bool {
  if self.acquiring is Some(_) {
    return false
  }
  let failed_closed = match self.failed {
    None => true
    Some(close) =>
      if close() {
        self.failed = None
        true
      } else {
        false
      }
  }
  close_resident_source_inputs(self.opened) && failed_closed
}

///|
/// Prepare the acquisition selected by the same captured DAG. The receipt
/// cursor owns the inventory position; the checked Task must match that input.
pub fn ResidentSourceCompute::prepare_acquisition(
  self : Self,
  checked_slot : Int32,
) -> Result[ResidentSourceAcquisitionTask, ResidentSourceComputeIssue] {
  guard !self.stopping &&
    self.pending_sources is Some(pending) &&
    pending.acquiring is None &&
    pending.failed is None &&
    pending.inputs.get(pending.opened.length()) is Some(input) &&
    input.original.task == checked_slot else {
    return Err(Unavailable)
  }
  pending.acquiring = Some(checked_slot)
  Ok(
    resident_source_acquisition_task(
      input,
      @strategy.captured_dag_ledger(self.run),
      pending.inputs.length(),
      pending.occurrence,
      self.observe,
      Some(reference => !self.stopping && (pending.authorize_source)(reference)),
    ),
  )
}

///|
/// Return the original physical outcome to the selected slot. Refusal retains
/// the exact close callback and leaves the slot incomplete.
pub fn ResidentSourceCompute::complete_acquisition(
  self : Self,
  checked_slot : Int32,
  result : Result[
    ResidentOpenedSourceInput,
    (ResidentSourceComputeIssue, () -> Bool),
  ],
) -> Result[Unit, ResidentSourceComputeIssue] {
  guard self.pending_sources is Some(pending) &&
    pending.acquiring == Some(checked_slot) else {
    return Err(Unavailable)
  }
  let returned = () => pending.acquiring = None
  defer returned()
  let acquired = match result {
    Ok(value) => value
    Err((issue, close)) => {
      self.stopping = true
      pending.failed = Some(close)
      return Err(issue)
    }
  }
  let effect_source = match pending.effect {
    Some(bound) => {
      guard acquired.evidence.capture is NativeReceipt(capture) else {
        self.stopping = true
        pending.failed = Some(() => close_resident_source_inputs([acquired]))
        return Err(UnsupportedGraph)
      }
      Some({
        bound,
        owner: @host.prepared_client_effect_run_computation(bound),
        requirement: acquired.evidence.requirement,
        capture,
      })
    }
    None => None
  }
  let ledger = @strategy.captured_dag_ledger(self.run)
  let outcome : Result[Unit, ResidentSourceComputeIssue] = match
    acquired.original_capture(ledger) {
    Ok((slot, capture, holding)) if slot == checked_slot =>
      @strategy.complete_captured_acquisition(
        self.run,
        slot,
        capture,
        holding,
        release_confirmed=() => self.source_closed.val,
      ).map_err(issue => Run(Run(issue)))
    _ => Err(Source(ForeignInput))
  }
  if outcome is Err(issue) {
    self.stopping = true
    pending.failed = Some(() => {
      close_resident_source_inputs([acquired], release_from=Some(ledger))
    })
    return Err(issue)
  }
  pending.opened.push(acquired)
  self.acquired_sources.push(acquired.evidence)
  self.effect_source = effect_source
  if pending.opened.length() == pending.inputs.length() {
    if pending.opened.length() == 1 {
      self.capture = Some(acquired.evidence.source)
    }
    if self.observe is Some(record) && !record(ProducerCaptured) {
      self.stopping = true
      return Err(ObservationUnrecorded(ProducerCaptured))
    }
  }
  Ok(())
}

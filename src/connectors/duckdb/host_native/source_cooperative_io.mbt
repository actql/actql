///|
pub(all) enum CooperativeSourceFailure {
  Binding(NativeReadOnlySourceIssue)
  Read(NativeAcquisitionExecutionIssue)
  BroadRead(@duckdb_host.BroadHostIssue)
  Transport
  SourceNotCurrent
  Capture
}

///|
pub(all) struct CooperativeSourceCapture {
  capture : @duckdb_host.NativeHostSourceCapture
  close : () -> Bool
}

///|
/// The existing issuer consumes physical frames from one admitted session. No
/// transaction or journal callback is kept across a physical wait here.
pub async fn read_cooperative_source(
  binding : NativeReadOnlySourceBinding,
  setup : @duckdb_host.NativeHostConfiguration,
  nonce : String,
  physical : @duckdb_host.CooperativeSourceRead,
  current : () -> Bool,
  charge? : (Int64) -> Bool,
) -> Result[CooperativeSourceCapture, (CooperativeSourceFailure, () -> Bool)] noraise {
  let expected = @duckdb_host.configured_native_host_source(setup)
  if expected != (binding.source_ref, binding.source_contract_cid) {
    return Err((Binding(ForeignSource), () => true))
  }
  let settled = Ref(false)
  let run = match
    @duckdb_host.start_configured_native_host(setup, nonce, _ => settled.val) {
    Ok(value) => value
    Err(issue) => return Err((Read(Host(issue)), () => true))
  }
  let limits = @duckdb_host.configured_native_host_limits(setup)
  let transport = read_cooperative_source_receipts(
    binding,
    limits.transport,
    {
      result: limits.physical,
      max_parameters: limits.completion.records.max_parameters,
      max_sql_bytes: limits.completion.records.max_bytes,
      transfer_bytes: limits.completion.max_received_bytes.to_int64(),
    },
    physical,
    Native(run, limits),
    current,
    charge?,
  )
  let close_run = () => {
    settled.val = false
    @duckdb_host.close_native_host(run)
  }
  let close = match transport {
    Ok(close_physical) =>
      () => {
        close_run()
        close_physical()
      }
    Err((issue, close_physical)) =>
      return Err(
        (
          issue,
          () => {
            close_run()
            close_physical()
          },
        ),
      )
  }
  settled.val = true
  let observation = match
    @duckdb_host.complete_native_host(run, limits.completion) {
    Ok(value) => value
    Err(issue) => return Err((Read(Host(issue)), close))
  }
  match
    @duckdb_host.capture_native_host_source(
      run,
      observation,
      false,
      limits.output_rows,
      limits.retention,
      limits.output_entries,
      limits.output_name_bytes,
    ) {
    Ok(capture) => Ok({ capture, close, })
    Err(_) => Err((Capture, close))
  }
}

///|
/// A completed physical scan. The checked Broad owner stays live until its
/// existing Local residual and Source capture have been released.
pub(all) struct BroadSourceScan {
  run : @duckdb_host.BroadHostRun
  close : () -> Bool
}

///|
fn SourceReceiptIssue::source_failure(
  self : SourceReceiptIssue,
) -> CooperativeSourceFailure {
  match self {
    NativeRead(issue) => Read(issue)
    BroadRead(issue) => BroadRead(issue)
  }
}

///|
pub async fn read_cooperative_broad_source(
  binding : NativeReadOnlySourceBinding,
  setup : @duckdb_host.BroadHostConfiguration,
  nonce : String,
  physical : @duckdb_host.CooperativeSourceRead,
  current : () -> Bool,
  charge? : (Int64) -> Bool,
) -> Result[BroadSourceScan, (CooperativeSourceFailure, () -> Bool)] noraise {
  let expected = @duckdb_host.configured_broad_host_source(setup)
  if expected != (binding.source_ref, binding.source_contract_cid) {
    return Err((Binding(ForeignSource), () => true))
  }
  let settled = Ref(false)
  let run = match
    @duckdb_host.start_configured_broad_host(setup, nonce, _ => settled.val) {
    Ok(value) => value
    Err(issue) => return Err((BroadRead(issue), () => true))
  }
  let limits = @duckdb_host.configured_broad_host_limits(setup)
  let transport = read_cooperative_source_receipts(
    binding,
    limits.transport,
    {
      result: limits.physical,
      max_parameters: limits.completion.records.max_parameters,
      max_sql_bytes: limits.completion.records.max_bytes,
      transfer_bytes: limits.completion.retention.received_wire_bytes.to_int64(),
    },
    physical,
    Broad(run, limits.transport),
    current,
    charge?,
  )
  let close_physical = match transport {
    Ok(close) => close
    Err((issue, close)) =>
      return Err(
        (
          issue,
          () => {
            @duckdb_host.close_broad_host(run)
            close()
          },
        ),
      )
  }
  settled.val = true
  Ok({
    run,
    close: () => {
      settled.val = false
      @duckdb_host.close_broad_host(run)
      close_physical()
    },
  })
}

///|
async fn read_cooperative_source_receipts(
  binding : NativeReadOnlySourceBinding,
  limits : @duckdb.TransportColumnLimits,
  bounds : @duckdb_host.CooperativePhysicalBounds,
  physical : @duckdb_host.CooperativeSourceRead,
  owner : SourceReceiptOwner,
  current : () -> Bool,
  charge? : (Int64) -> Bool,
) -> Result[() -> Bool, (CooperativeSourceFailure, () -> Bool)] noraise {
  let failure : Ref[CooperativeSourceFailure?] = Ref(None)
  let report = (issue : CooperativeSourceFailure) => {
    if failure.val is None {
      failure.val = Some(issue)
    }
    false
  }
  let require_current = () => current() || report(SourceNotCurrent)
  let settlement = physical(
    binding.path,
    binding.memory_bytes,
    limits,
    bounds,
    command => {
      for kind in source_receipt_order {
        if !require_current() {
          return false
        }
        let (statement, receiver) = match owner.prepare(kind) {
          Ok(value) => value
          Err(issue) => return report(issue.source_failure())
        }
        let receive = (result : Result[Unit, SourceReceiptIssue]) => {
          match result {
            Ok(_) => true
            Err(issue) => report(issue.source_failure())
          }
        }
        if !command(statement, text => receive(receiver.begin(text)), (
            rows,
            text,
          ) => receive(receiver.accept(rows, text))) ||
          failure.val is Some(_) {
          return false
        }
        if !receive(receiver.finish()) {
          return false
        }
      }
      true
    },
    require_current,
    { start: () => true, charge: charge.unwrap_or(_ => true), },
  )
  if !settlement.completed || !(settlement.closed)() || failure.val is Some(_) {
    return Err((failure.val.unwrap_or(Transport), settlement.closed))
  }
  if !current() {
    return Err((SourceNotCurrent, settlement.closed))
  }
  Ok(settlement.closed)
}

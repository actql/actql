///|
priv enum LocalStoreOperationOrigin {
  StoreFromIdle
  StoreFromRead
  StoreFromBusiness
}

///|
#derive(Eq)
priv enum LocalStoreOperationPhase {
  StoreRouteIdle
  StoreRouteRead
  StoreRouteSqlite
  StoreRoutePending
}

///|
// The observation route owns only the existing Host Read/SQLite pair. It has
// no retained execution to suspend or resume, and cannot enter business work.
priv enum LocalStoreOperationDomain {
  StoreBusinessDomain(@arena.InstalledArenaRetainedExecution)
  StoreRunObservationDomain
}

///|
pub(all) enum NativeLocalStoreOperationIssue {
  StoreOperationUnavailable
  StoreOperationForeignOriginal
  StoreOperationCapture(NativeLocalAdoptionIssue)
  StoreOperationResources(@arena.InstalledArenaLocalHostResourcesIssue)
  StoreOperationExecution(@arena.InstalledArenaRetainedExecutionIssue)
  StoreOperationSqlite(@sqlite.NativeSqliteIssue)
}

///|
pub(all) enum NativeLocalStoreOperationBacking {
  PinnedJournal
  ScopedLibrary(@sqlite.Library)
}

///|
/// Prepare routing custody outside the individual Read and business scopes.
/// The backing selects the physical bridge and the retained execution selects
/// its domain. Activation still checks the original resources and authority.
pub fn prepare_native_local_original_store_operation(
  capture : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  backing : NativeLocalStoreOperationBacking,
  execution? : @arena.InstalledArenaRetainedExecution,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  let domain = match execution {
    Some(execution) => StoreBusinessDomain(execution)
    None => StoreRunObservationDomain
  }
  prepare_original_store_operation_bridge(capture, domain, runtime, backing)
}

///|
// Original routing custody, never a callback/permission factory. The fixed
// bridge retains this receiver; it does not retain the bridge in return.
priv struct NativeLocalStoreOperationReceiver {
  capture : NativeLocalJournalCapture
  mut domain : LocalStoreOperationDomain
  runtime : NativeLocalPackagedRuntime
  library : @sqlite.Library?
  pinned_database : @sqlite.Database?
  mut original : NativeLocalJournalOriginalResources?
  mut ready : Bool
  mut closing : Bool
  mut closed : Bool
  mut cleanup : Bool
  mut origin : LocalStoreOperationOrigin?
  mut phase : LocalStoreOperationPhase
  mut business_pending : Bool
  mut borrowed_read : Bool
  mut source_control : NativeLocalSourceControl?
  mut waiting_model_read : NativeLocalAsyncRead?
  mut retained_route_return_issue : NativeLocalStoreOperationIssue?
  mut reading_saved_result_chunk : Bool
  mut observing_save_cancellation : Bool
  mut return_acknowledged : Bool
  mut model_values_stop : NativePublishedModelStop?
  mut run_stop_after_return : (() -> Result[
    NativeStoppedPublishedRun?,
    NativeLocalAdoptionIssue,
  ])?
  mut returned_business_stop_read : Bool
  mut primary : NativeLocalStoreOperationIssue?
  mut cleanup_issue : NativeLocalStoreOperationIssue?
  // Same Read retains every prepared delivery, including failed constructors.
  mut delivery_preparation_bytes : Int64
  // One fixed scalar on the same outer coordinator. Index output remains
  // additive while later validators borrow it; temporary checks take maxima.
  mut publication_preparation_bytes : Int64
}

///|
priv struct NativeLocalSourceControl {
  key : NativeLocalSourceControlKey
  publication_store : @publication_store.Store?
  cancel : (() -> Unit)?
  mut return_physical : (() -> Unit)?
  mut reading : Bool
  mut stop_requested : Bool
}

///|
#derive(Eq, Hash)
priv struct NativeLocalSourceControlKey {
  namespace_id : String
  scope : String
  definition_cid : String
}

///|
// Keep both records before activation. Explicit metadata retirement follows
// the actual Store/Database and outstanding scope acknowledgements.
struct NativeLocalStoreOperation {
  receiver : NativeLocalStoreOperationReceiver
  mut bridge : @sqlite.NativeStoreOperationOriginal?
}

///|
fn NativeLocalStoreOperationReceiver::store_read_is_active(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources,
) -> Bool {
  self.ready &&
  !self.cleanup &&
  self.primary is None &&
  self.phase == StoreRouteRead &&
  original.active_phase is Some(@arena.HostRead) &&
  original.store_operation is Some(operation) &&
  physical_equal(operation, self)
}

///|
#cfg(target="js")
fn NativeLocalStoreOperationReceiver::store_read_current(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources,
) -> Bool {
  !self.closed && !self.closing && self.store_read_is_active(original)
}

///|
fn NativeLocalStoreOperationReceiver::store_scope_pending(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources?,
) -> Bool {
  self.origin is Some(_) ||
  self.phase != StoreRouteIdle ||
  (
    original is Some(resources) &&
    resources.store_operation is Some(operation) &&
    physical_equal(operation, self)
  )
}

///|
#cfg(target="js")
fn NativeLocalStoreOperationReceiver::store_needs_cleanup(
  self : NativeLocalStoreOperationReceiver,
) -> Bool {
  self.closing || self.primary is Some(_)
}

///|
fn native_local_store_operation_receiver(
  capture : NativeLocalJournalCapture,
  domain : LocalStoreOperationDomain,
  runtime : NativeLocalPackagedRuntime,
  library~ : @sqlite.Library? = None,
  pinned_database~ : @sqlite.Database? = None,
) -> NativeLocalStoreOperationReceiver {
  {
    capture,
    domain,
    runtime,
    library,
    pinned_database,
    original: None,
    ready: false,
    closing: false,
    closed: false,
    cleanup: false,
    origin: None,
    phase: StoreRouteIdle,
    business_pending: false,
    borrowed_read: false,
    source_control: None,
    waiting_model_read: None,
    retained_route_return_issue: None,
    reading_saved_result_chunk: false,
    observing_save_cancellation: false,
    return_acknowledged: false,
    model_values_stop: None,
    run_stop_after_return: None,
    returned_business_stop_read: false,
    primary: None,
    cleanup_issue: None,
    delivery_preparation_bytes: 0L,
    publication_preparation_bytes: 0L,
  }
}

///|
// The callback is a constructor duty on the original active Read. It cannot
// authorize publication, change the business Ledger or acknowledge cleanup.
fn NativeLocalStoreOperationReceiver::prepare_publication_construction(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
  retained : Int64,
  execution : Int64,
  contiguous : Int64,
  retained_output : Int32,
) -> Int32 {
  let (_, original) = match self.originals(library, false) {
    Ok(value) => value
    Err(issue) => return self.refuse(issue)
  }
  guard self.store_read_is_active(original) &&
    self.origin is Some(_) &&
    retained >= 0L &&
    execution >= 0L &&
    @resources.valid_working_placement(contiguous) &&
    (retained_output == 0 || retained_output == 1) else {
    return self.refuse(StoreOperationUnavailable)
  }
  // An index issued after this flight returns must still be allocated in the
  // SAME original Journal Read, never in a restored business or idle scope.
  if retained_output == 1 && !(self.origin is Some(StoreFromRead)) {
    return self.refuse(StoreOperationUnavailable)
  }
  guard @execution.checked_preparation_add_product(
      self.delivery_preparation_bytes,
      self.publication_preparation_bytes,
      1L,
    )
    is Some(prior) &&
    @execution.checked_preparation_add_product(
      prior,
      original.metadata_retained(),
      1L,
    )
    is Some(coheld) &&
    @execution.checked_preparation_add_product(coheld, retained, 1L)
    is Some(retained_peak) &&
    @execution.checked_preparation_add_product(coheld, execution, 1L)
    is Some(execution_peak) else {
    return self.refuse(StoreOperationUnavailable)
  }
  if retained_output == 1 {
    guard @execution.checked_preparation_add_product(
        self.publication_preparation_bytes,
        retained,
        1L,
      )
      is Some(next) else {
      return self.refuse(StoreOperationUnavailable)
    }
    // Keep a failed acquisition's same duty/prefix. No later normal call
    // can spend or refund this record after the original refusal is latched.
    self.publication_preparation_bytes = next
  }
  match
    original.host.prepare_domain_original_read_construction(
      original.read,
      retained_peak,
      execution_peak,
      contiguous,
    ) {
    Err(issue) => self.refuse(StoreOperationResources(@arena.Read(issue)))
    Ok(_) =>
      if self.closing ||
        self.capture.closing ||
        original.interrupted ||
        !(original.active_phase is Some(@arena.HostRead)) ||
        !(original.store_operation is Some(active) &&
        physical_equal(active, self)) {
        self.refuse(StoreOperationUnavailable)
      } else {
        0
      }
  }
}

///|
/// Exact Buffer(size_hint=target) backing and its to_bytes copy coexist.
/// The original Read's row/input basis is unchanged and remains additive.
/// The selected ABI supplies contiguous requests independently of the tariff.
pub fn native_local_result_delivery_window_construction(
  target : Int32,
) -> (Int64, Int64, Int64)? {
  if target < 1 || target > 16777216 {
    return None
  }
  guard @execution.preparation_representation_cost({
      // Buffer1H1R1W, its exact Byte array1H and returned Bytes1H.
      record_headers: 3L,
      reference_slots: 1L,
      scalar_words: 1L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 2L * target.to_int64(),
    })
    is Some(bytes) else {
    return None
  }
  Some(
    (
      bytes,
      bytes,
      Int64::max(
        @resources.managed_byte_buffer_placement(target.to_int64() + 1L),
        @resources.managed_record_placement(1L, 1L),
      ),
    ),
  )
}

///|
/// The SAME shared Result-read quote plus this Native output window. The
/// second component is a selected-runtime largest-block bound, not logical
/// bytes substituted for allocator geometry or a new resource admission.
pub fn native_local_result_delivery_preparation_capacity(
  row : Int32,
  frame : Int32,
  schema_units : Int32,
  nodes : Int32,
) -> (Int64, Int64, Int64)? {
  guard row > 0 &&
    frame > 0 &&
    frame <= 16777216 &&
    schema_units >= 0 &&
    nodes > 0 &&
    @local.result_read_frame_cost(row, frame) is Some(frames) &&
    @local.result_read_row_cost(row, nodes) is Some(values) &&
    @local.result_read_schema_cost(schema_units, nodes) is Some(schema) &&
    native_local_result_delivery_window_construction(frame)
    is Some((window, _, block)) &&
    @execution.checked_preparation_add_product(frames, values, 1L)
    is Some(total) &&
    @execution.checked_preparation_add_product(total, schema, 1L) is Some(total) &&
    @execution.checked_preparation_add_product(total, window, 1L) is Some(total) else {
    return None
  }
  // The pinned StringBuilder doubles its UInt16 backing to cover required
  // units. CSV can double the bounded canonical row's quote characters;
  // JSON/JSONL add at most one framing delimiter. Their StringBuilder growth
  // adds the independent factor two before output-limit enforcement.
  // Schema/field spellings and bounded reference arrays are independent.
  let text_slots = 4L *
    (
      Int64::max(row.to_int64(), schema_units.to_int64() + nodes.to_int64()) +
      1L
    )
  @resources.managed_text_reference_placement(
    text_slots,
    reference_slots=2L * Int32::max(nodes, frame).to_int64(),
  ).map(span => (total, total, Int64::max(block, span)))
}

///|
fn NativeLocalStoreOperationReceiver::prepare_delivery_workspace(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
  row : Int32,
  frame : Int32,
  schema_units : Int32,
  nodes : Int32,
) -> Int32 {
  let (_, original) = match self.originals(library, false) {
    Ok(value) => value
    Err(issue) => return self.refuse(issue)
  }
  guard self.store_read_is_active(original) &&
    self.origin is Some(_) &&
    native_local_result_delivery_preparation_capacity(
      row, frame, schema_units, nodes,
    )
    is Some((retained, execution, contiguous)) &&
    retained == execution &&
    @execution.checked_preparation_add_product(
      self.delivery_preparation_bytes,
      retained,
      1L,
    )
    is Some(total) else {
    return self.refuse(StoreOperationUnavailable)
  }
  // Keep this original constructor obligation before fallible acquisition.
  // Failure stays cleanup-only; another delivery cannot spend/refund it.
  self.delivery_preparation_bytes = total
  match
    original.host.prepare_domain_original_read_construction(
      original.read,
      total,
      total,
      contiguous,
    ) {
    Err(issue) => self.refuse(StoreOperationResources(@arena.Read(issue)))
    Ok(_) =>
      if self.closing ||
        self.capture.closing ||
        original.interrupted ||
        !(original.active_phase is Some(@arena.HostRead)) ||
        !(original.store_operation is Some(active) &&
        physical_equal(active, self)) {
        self.refuse(StoreOperationUnavailable)
      } else {
        0
      }
  }
}

///|
fn NativeLocalStoreOperationReceiver::prepare_delivery_window(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
  target : Int32,
) -> Int32 {
  let (_, original) = match self.originals(library, false) {
    Ok(value) => value
    Err(issue) => return self.refuse(issue)
  }
  guard self.store_read_is_active(original) &&
    self.origin is Some(_) &&
    native_local_result_delivery_window_construction(target)
    is Some((retained, execution, contiguous)) else {
    return self.refuse(StoreOperationUnavailable)
  }
  match
    original.host.prepare_domain_original_read_construction(
      original.read,
      retained,
      execution,
      contiguous,
    ) {
    Err(issue) => self.refuse(StoreOperationResources(@arena.Read(issue)))
    Ok(_) =>
      if self.closing ||
        self.capture.closing ||
        original.interrupted ||
        !(original.active_phase is Some(@arena.HostRead)) ||
        !(original.store_operation is Some(active) &&
        physical_equal(active, self)) {
        self.refuse(StoreOperationUnavailable)
      } else {
        0
      }
  }
}

///|
fn NativeLocalStoreOperationReceiver::refuse(
  self : NativeLocalStoreOperationReceiver,
  issue : NativeLocalStoreOperationIssue,
) -> Int32 {
  if self.primary is None {
    self.primary = Some(issue)
  } else if self.cleanup_issue is None {
    self.cleanup_issue = Some(issue)
  }
  self.ready = false
  -1
}

///|
fn NativeLocalStoreOperationReceiver::originals(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
  cleanup : Bool,
) -> Result[
  (NativeLocalHostConnection, NativeLocalJournalOriginalResources),
  NativeLocalStoreOperationIssue,
] {
  let matching_library = match (self.library, library) {
    (Some(expected), Some(original)) => physical_equal(expected, original)
    (None, None) => true
    _ => false
  }
  if self.closed || !matching_library {
    return Err(StoreOperationForeignOriginal)
  }
  guard self.capture.opening is JournalAcquired(host) &&
    self.capture.original_resources is Some(original) else {
    return Err(StoreOperationUnavailable)
  }
  if original.store_operation is Some(active) && !physical_equal(active, self) {
    return Err(StoreOperationForeignOriginal)
  }
  if self.original is Some(retained) && !physical_equal(retained, original) {
    return Err(StoreOperationForeignOriginal)
  }
  if cleanup {
    guard self.original is Some(_) else {
      return Err(StoreOperationUnavailable)
    }
    return Ok((host, original))
  }
  if self.closing ||
    self.capture.closing ||
    host.closed ||
    self.capture.read_operation_issue is Some(_) ||
    original.interrupted {
    return Err(StoreOperationUnavailable)
  }
  guard host.packaged_runtime is Some(binding) &&
    physical_equal(binding.current, self.runtime) else {
    return Err(StoreOperationForeignOriginal)
  }
  match library {
    Some(library) =>
      match original.host.borrow_local_host_sqlite(original.pair) {
        Err(issue) => return Err(StoreOperationResources(issue))
        Ok(current) if !physical_equal(current, library) =>
          return Err(StoreOperationForeignOriginal)
        Ok(_) => ()
      }
    None => {
      let current = self.pinned_database is Some(database) &&
        database.uses_pinned_local_journal() &&
        physical_equal(database, host.database)
      if !current {
        return Err(StoreOperationForeignOriginal)
      }
    }
  }
  match self.domain {
    StoreBusinessDomain(execution) =>
      if self.returned_business_stop_read {
        guard self.capture.read_operation.is_entered() &&
          original.host.confirm_domain_retained_execution_returned(execution)
          is Ok(_) else {
          return Err(StoreOperationUnavailable)
        }
        Ok((host, original))
      } else {
        original.host
        .require_domain_retained_execution_current(execution)
        .map(_ => (host, original))
        .map_err(issue => StoreOperationExecution(issue))
      }
    StoreRunObservationDomain => Ok((host, original))
  }
}

///|
fn NativeLocalStoreOperationReceiver::leave_phase(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  match original.host.leave_local_host_phase(original.pair) {
    Err(issue) => {
      original.interrupted = true
      self.phase = StoreRoutePending
      Err(StoreOperationResources(issue))
    }
    Ok(_) => {
      original.active_phase = None
      Ok(())
    }
  }
}

///|
fn NativeLocalStoreOperationReceiver::enter_phase(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources,
  phase : @arena.InstalledArenaLocalHostPhase,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  // Closing a Store ends that child's routing. The live Host still owns the
  // original Read and SQL pair. Only shutdown or an interrupted original
  // exchange needs the entry that retires the pair itself.
  let closing_original = self.capture.closing ||
    self.capture.read_operation_issue is Some(_) ||
    self.primary is Some(_) ||
    original.interrupted
  let entered = if self.cleanup && closing_original {
    original.host.enter_local_host_cleanup(original.pair, phase)
  } else {
    original.host.enter_local_host_phase(original.pair, phase)
  }
  match entered {
    Err(issue) => {
      original.interrupted = true
      self.phase = StoreRoutePending
      Err(StoreOperationResources(issue))
    }
    Ok(_) => {
      original.active_phase = Some(phase)
      self.phase = match phase {
        @arena.HostRead => StoreRouteRead
        @arena.HostSqlite => StoreRouteSqlite
      }
      Ok(())
    }
  }
}

///|
fn NativeLocalStoreOperationReceiver::activate_original(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  if self.ready || self.origin is Some(_) || self.phase != StoreRouteIdle {
    return Err(StoreOperationUnavailable)
  }
  let (_host, original) = match self.originals(library, false) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let read = match
    original.host.observe_local_host_consuming_read_scope(
      original.pair,
      original.read,
    ) {
    Ok(value) => value
    Err(issue) => return Err(StoreOperationResources(issue))
  }
  if self.domain is StoreBusinessDomain(execution) {
    let business = match
      original.host.observe_domain_retained_execution_scope(execution) {
      Ok(value) => value
      Err(issue) => return Err(StoreOperationExecution(issue))
    }
    if business != @resources.RetainedReadUnentered {
      return Err(StoreOperationUnavailable)
    }
  }
  let current = match read {
    @arena.ReadEntered => self.capture.check_current_in_original_read()
    @arena.ReadUnentered => {
      if original.active_phase is Some(_) ||
        !original.read.physical_control_scope_clear() {
        return Err(StoreOperationUnavailable)
      }
      self.capture.check_current_between_original_phases()
    }
  }
  match current {
    Err(issue) => Err(StoreOperationCapture(issue))
    Ok(_) => {
      self.original = Some(original)
      self.ready = true
      Ok(())
    }
  }
}

///|
fn NativeLocalStoreOperationReceiver::confirm_store_read(
  self : NativeLocalStoreOperationReceiver,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let lifetime_only = (
      self.reading_saved_result_chunk && self.origin is Some(StoreFromRead)
    ) ||
    (
      self.observing_save_cancellation &&
      self.origin is Some(StoreFromRead | StoreFromBusiness)
    )
  let checked = if lifetime_only && self.capture.read_operation.may_reuse() {
    // The operation already admitted this material. Each synchronous chunk or
    // cancellation probe still verifies the exact original physical lifetime.
    self.capture.check_original_read_lifetime()
  } else {
    self.capture.check_current_in_original_read()
  }
  checked.map_err(issue => StoreOperationCapture(issue))
}

///|
fn NativeLocalStoreOperationReceiver::begin_original(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  self.return_acknowledged = false
  if !self.ready ||
    self.primary is Some(_) ||
    self.origin is Some(_) ||
    self.phase != StoreRouteIdle {
    return Err(StoreOperationUnavailable)
  }
  let (_host, original) = match self.originals(library, false) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let read = match
    original.host.observe_local_host_consuming_read_scope(
      original.pair,
      original.read,
    ) {
    Ok(value) => value
    Err(issue) => return Err(StoreOperationResources(issue))
  }
  if self.returned_business_stop_read && !(read is @arena.ReadEntered) {
    return Err(StoreOperationUnavailable)
  }
  let business = match self.domain {
    StoreBusinessDomain(_) if self.returned_business_stop_read =>
      Some(@resources.RetainedReadUnentered)
    StoreBusinessDomain(execution) =>
      match original.host.observe_domain_retained_execution_scope(execution) {
        Ok(value) => Some(value)
        Err(issue) => return Err(StoreOperationExecution(issue))
      }
    StoreRunObservationDomain => None
  }
  if original.store_operation is Some(_) {
    return Err(StoreOperationUnavailable)
  }
  match (read, business) {
    (@arena.ReadEntered, None | Some(@resources.RetainedReadUnentered)) => {
      if !(original.active_phase is Some(@arena.HostRead)) {
        return Err(StoreOperationUnavailable)
      }
      original.store_operation = Some(self)
      self.origin = Some(StoreFromRead)
      self.phase = StoreRouteRead
      self.confirm_store_read()
    }
    (@arena.ReadUnentered, _) => {
      if original.active_phase is Some(_) {
        return Err(StoreOperationUnavailable)
      }
      original.store_operation = Some(self)
      if business is Some(@resources.RetainedReadEntered) {
        guard self.domain is StoreBusinessDomain(execution) else {
          return Err(StoreOperationUnavailable)
        }
        self.origin = Some(StoreFromBusiness)
        self.business_pending = true
        match original.host.leave_domain_retained_execution(execution) {
          Err(issue) => return Err(StoreOperationExecution(issue))
          Ok(_) => self.business_pending = false
        }
      } else {
        self.origin = Some(StoreFromIdle)
      }
      if !original.read.physical_control_scope_clear() {
        return Err(StoreOperationUnavailable)
      }
      match self.capture.check_current_between_original_phases() {
        Err(issue) => return Err(StoreOperationCapture(issue))
        Ok(_) => ()
      }
      self.enter_phase(original, @arena.HostRead)
    }
    _ => Err(StoreOperationUnavailable)
  }
}

///|
fn NativeLocalStoreOperationReceiver::begin_cleanup(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  self.return_acknowledged = false
  // A borrowed parent callback must return before its Read can be retired.
  // Only that same pending owner may acknowledge an interrupted leave.
  if self.capture.read_operation.is_entered() {
    return Err(StoreOperationUnavailable)
  }
  let (_, original) = match self.originals(library, true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  original.store_operation = Some(self)
  self.closing = true
  self.ready = false
  match self.domain {
    StoreBusinessDomain(execution) => {
      let business_scope = match
        original.host.observe_domain_retained_execution_scope(execution) {
        Ok(scope) => Ok(scope)
        Err(_) =>
          match
            original.host.confirm_domain_retained_execution_returned(execution) {
            Ok(_) => Ok(@resources.RetainedReadUnentered)
            Err(_) =>
              original.host.observe_domain_retained_execution_cleanup_scope(
                execution,
              )
          }
      }
      match business_scope {
        Ok(@resources.RetainedReadUnentered) => self.business_pending = false
        Ok(@resources.RetainedReadEntered) | Err(_) =>
          // A successful prior resume can leave the real business frame entered
          // after its attempted-switch latch cleared. Observe that same frame;
          // neither the latch nor a failed observation proves it was left.
          match original.host.leave_domain_retained_execution(execution) {
            Err(issue) =>
              // A failed original C entry can retain only its nominal attempt. The
              // existing cleanup port verifies this SAME context/lease had no C
              // entry, unwinds its saved preparation scope, and never revives use.
              match
                original.host.finish_domain_retained_execution_failed_entry_cleanup(
                  execution,
                ) {
                Err(cleanup) => {
                  self.refuse(StoreOperationExecution(issue)) |> ignore
                  self.refuse(StoreOperationExecution(cleanup)) |> ignore
                  return Err(self.primary.unwrap_or(StoreOperationUnavailable))
                }
                Ok(_) => self.business_pending = false
              }
            Ok(_) => self.business_pending = false
          }
      }
    }
    StoreRunObservationDomain =>
      if self.business_pending || self.origin is Some(StoreFromBusiness) {
        return Err(StoreOperationUnavailable)
      }
  }
  match original.finish_pending_store_leave(self) {
    Err(issue) => return Err(StoreOperationCapture(issue))
    Ok(_) => ()
  }
  if !original.read.physical_control_scope_clear() {
    return Err(StoreOperationUnavailable)
  }
  self.cleanup = true
  self.origin = Some(StoreFromIdle)
  self.enter_phase(original, @arena.HostRead)
}

///|
fn NativeLocalStoreOperationReceiver::route(
  self : NativeLocalStoreOperationReceiver,
  library : @sqlite.Library?,
  tag : Int32,
) -> Int32 {
  // C still requires this exact outstanding flight before invoking tag3.
  // A cached actual return ACK cannot start another operation; every new
  // begin invalidates it before its first attempted acquisition.
  if tag == 3 &&
    self.return_acknowledged &&
    self.phase == StoreRouteIdle &&
    self.origin is None &&
    !self.business_pending &&
    !self.borrowed_read {
    return match self.originals(library, true) {
      Ok(_) => 0
      Err(issue) => self.refuse(issue)
    }
  }
  let result = match tag {
    -1 => self.activate_original(library)
    0 => self.begin_original(library)
    4 => self.begin_cleanup(library)
    1 | 2 | 3 => {
      let originals = self.originals(library, self.cleanup)
      match originals {
        Err(issue) => Err(issue)
        Ok((_host, original)) =>
          if !(original.store_operation is Some(active) &&
            physical_equal(active, self)) {
            Err(StoreOperationUnavailable)
          } else if !self.cleanup && (!self.ready || self.primary is Some(_)) {
            Err(StoreOperationUnavailable)
          } else if tag == 1 && self.phase == StoreRouteRead {
            match self.leave_phase(original) {
              Err(issue) => Err(issue)
              Ok(_) => self.enter_phase(original, @arena.HostSqlite)
            }
          } else if tag == 2 && self.phase == StoreRouteSqlite {
            match self.leave_phase(original) {
              Err(issue) => Err(issue)
              Ok(_) => self.enter_phase(original, @arena.HostRead)
            }
          } else if tag == 3 &&
            self.cleanup &&
            self.phase == StoreRoutePending &&
            self.origin is Some(_) {
            // Retry only the same failed original return, never a SQL body.
            match original.finish_pending_store_leave(self) {
              Err(issue) => Err(StoreOperationCapture(issue))
              Ok(_) => {
                self.acknowledge_return(original)
                Ok(())
              }
            }
          } else if tag == 3 &&
            self.phase == StoreRouteRead &&
            self.origin is Some(origin) {
            let current = if self.cleanup {
              Ok(())
            } else {
              self.confirm_store_read()
            }
            match current {
              Err(issue) => Err(issue)
              Ok(_) => {
                let left = if !self.cleanup && origin is StoreFromRead {
                  Ok(())
                } else {
                  self.leave_phase(original)
                }
                match left {
                  Err(issue) => Err(issue)
                  Ok(_) => {
                    let resumed = if !self.cleanup &&
                      origin is StoreFromBusiness {
                      match
                        self.capture.check_current_between_original_phases() {
                        Err(issue) => Err(StoreOperationCapture(issue))
                        Ok(_) =>
                          match self.domain {
                            StoreRunObservationDomain =>
                              Err(StoreOperationUnavailable)
                            StoreBusinessDomain(execution) => {
                              self.business_pending = true
                              original.host
                              .enter_domain_retained_execution(execution)
                              .map_err(issue => StoreOperationExecution(issue))
                            }
                          }
                      }
                    } else {
                      Ok(())
                    }
                    match resumed {
                      Err(issue) => Err(issue)
                      Ok(_) => {
                        // Actual original restoration/leave acknowledged. Only
                        // now release this flight and its retained cycle.
                        self.acknowledge_return(original)
                        Ok(())
                      }
                    }
                  }
                }
              }
            }
          } else {
            Err(StoreOperationUnavailable)
          }
      }
    }
    _ => Err(StoreOperationUnavailable)
  }
  match result {
    Ok(_) => 0
    Err(issue) => self.refuse(issue)
  }
}

///|
fn NativeLocalStoreOperationReceiver::acknowledge_return(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources,
) -> Unit {
  original.store_operation = None
  self.business_pending = false
  if self.cleanup {
    self.borrowed_read = false
  }
  self.origin = None
  self.phase = StoreRouteIdle
  self.cleanup = false
  self.return_acknowledged = true
}

///|
/// Finish only this receiver's recorded scope duty after its borrowed parent
/// callback returns. No Store/DB/Library close or SQL replay is performed here.
pub fn NativeLocalStoreOperation::retry_scope_cleanup(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  if self.receiver.capture.read_operation.is_entered() {
    return Err(StoreOperationUnavailable)
  }
  guard self.bridge is Some(bridge) else {
    return Err(StoreOperationUnavailable)
  }
  match self.pending_scope() {
    Ok(false) => return Ok(())
    Err(issue) => return Err(issue)
    Ok(true) => ()
  }
  // First retry the SAME outstanding return. In particular a cleanup flight
  // can have entered successfully and lost only its tag3 return: another
  // cleanup entry must not bypass or duplicate that flight. No-flight leave
  // refuses in C before a callback, and never acknowledges a borrowed parent.
  if bridge.leave_store() is Ok(_) {
    match self.pending_scope() {
      Ok(false) => return Ok(())
      Err(issue) => return Err(issue)
      // A completed Store flight can still owe return of its borrowed parent
      // business frame. Keep that distinct duty until cleanup's actual ACK.
      Ok(true) => ()
    }
  }
  match bridge.enter_cleanup() {
    Err(issue) => return Err(StoreOperationSqlite(issue))
    Ok(_) => ()
  }
  match bridge.leave_store() {
    Err(issue) => return Err(StoreOperationSqlite(issue))
    Ok(_) => ()
  }
  match self.pending_scope() {
    Ok(false) => Ok(())
    Ok(true) => Err(StoreOperationUnavailable)
    Err(issue) => Err(issue)
  }
}

///|
pub fn NativeLocalStoreOperation::activate(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  guard self.bridge is Some(bridge) else {
    return Err(StoreOperationUnavailable)
  }
  match bridge.activate() {
    Ok(_) => Ok(())
    Err(issue) => {
      let retained = self.receiver.primary.unwrap_or(
        StoreOperationSqlite(issue),
      )
      self.receiver.refuse(retained) |> ignore
      Err(retained)
    }
  }
}

///|
/// Borrow only the activated original; SQLite still binds its exact Database.
pub fn NativeLocalStoreOperation::sqlite_original(
  self : NativeLocalStoreOperation,
) -> Result[
  @sqlite.NativeStoreOperationOriginal,
  NativeLocalStoreOperationIssue,
] {
  if !self.receiver.ready || self.receiver.closing || self.receiver.closed {
    return Err(self.receiver.primary.unwrap_or(StoreOperationUnavailable))
  }
  match self.bridge {
    None => Err(StoreOperationUnavailable)
    Some(bridge) => Ok(bridge)
  }
}

///|
/// Observe this same routing original's outstanding scope duty. An idle result
/// does not acknowledge Store, Database, Library, domain or Host retirement.
pub fn NativeLocalStoreOperation::pending_scope(
  self : NativeLocalStoreOperation,
) -> Result[Bool, NativeLocalStoreOperationIssue] {
  guard self.bridge is Some(bridge) && !self.receiver.closed else {
    return Err(StoreOperationUnavailable)
  }
  let pending = match bridge.pending_scope() {
    Ok(value) => value
    Err(issue) => return Err(StoreOperationSqlite(issue))
  }
  let receiver = self.receiver
  Ok(
    pending ||
    receiver.borrowed_read ||
    receiver.business_pending ||
    receiver.store_scope_pending(receiver.original),
  )
}

///|
/// Only routing metadata. This does not close the Store or acknowledge its DB,
/// Library, Read, retained output, domain, Host or descriptor retirement.
pub fn NativeLocalStoreOperation::close_checked(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  match self.bridge {
    None => Ok(())
    Some(bridge) => {
      match self.pending_scope() {
        Err(issue) => return Err(issue)
        Ok(true) => return Err(StoreOperationUnavailable)
        Ok(false) => ()
      }
      match bridge.close_checked() {
        Err(issue) => return Err(StoreOperationSqlite(issue))
        Ok(_) => ()
      }
      if self.receiver.pinned_database is Some(database) {
        match database.return_pinned_store_operation(bridge) {
          Err(issue) => return Err(StoreOperationSqlite(issue))
          Ok(_) => ()
        }
      }
      if self.receiver.original is Some(original) &&
        original.combined_store_operation is Some(operation) &&
        physical_equal(operation, self) {
        original.combined_store_operation = None
        self.receiver.capture.notify_original_read_return()
      }
      self.bridge = None
      self.receiver.closed = true
      self.receiver.ready = false
      Ok(())
    }
  }
}

///|
/// Use only this command's already-open Journal under its original captured
/// Read. Business uses the same bridge already bound by the combined Store.
/// Keep this operation before entry, including a failed binding/return.
pub fn NativeLocalStoreOperation::begin_captured_journal_read(
  self : NativeLocalStoreOperation,
) -> Result[@sqlite.NativeStoreWrite, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard receiver.capture.read_operation.may_reuse() &&
    !receiver.capture.closing &&
    !receiver.closing &&
    !receiver.closed else {
    return Err(receiver.primary.unwrap_or(StoreOperationUnavailable))
  }
  if !receiver.ready {
    guard receiver.domain is StoreRunObservationDomain else {
      return Err(receiver.primary.unwrap_or(StoreOperationUnavailable))
    }
    match self.activate() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  let (host, original) = match receiver.originals(receiver.library, false) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard self.bridge is Some(bridge) &&
    original.active_phase is Some(@arena.HostRead) &&
    original.store_operation is None else {
    return Err(StoreOperationUnavailable)
  }
  let bound = host.database.matches_original_store_operation(bridge)
  if !bound && receiver.domain is StoreBusinessDomain(_) {
    return Err(StoreOperationForeignOriginal)
  }
  let access = match host.database.enter_store_operation(Some(bridge)) {
    Err(issue) => {
      let retained = receiver.primary.unwrap_or(StoreOperationSqlite(issue))
      receiver.refuse(retained) |> ignore
      return Err(retained)
    }
    Ok(access) => access
  }
  if !bound {
    match host.database.bind_original_store_operation(bridge) {
      Err(issue) => {
        let retained = StoreOperationSqlite(issue)
        receiver.refuse(retained) |> ignore
        return Err(retained)
      }
      Ok(_) => ()
    }
  }
  Ok(access)
}

///|
/// Return only the same original flight. This performs the existing captured
/// Read current check; it is not Database, Session or Library retirement.
pub fn NativeLocalStoreOperation::finish_captured_journal_read(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard receiver.capture.read_operation.is_entered() &&
    receiver.capture.opening is JournalAcquired(host) &&
    receiver.origin is Some(StoreFromRead) &&
    self.bridge is Some(bridge) &&
    host.database.matches_original_store_operation(bridge) else {
    return Err(receiver.primary.unwrap_or(StoreOperationUnavailable))
  }
  match bridge.leave_store() {
    Ok(_) => Ok(())
    Err(issue) => {
      let retained = receiver.primary.unwrap_or(StoreOperationSqlite(issue))
      receiver.refuse(retained) |> ignore
      Err(retained)
    }
  }
}

///|
/// Give Publication the same SQLite receiver and state-root lease that the
/// Host already holds. Each Store loan shares the clock confirmations of
/// that Journal. Returning a payload Store does not end the Journal lifetime.
pub fn NativeLocalStoreOperation::combined_journal_original(
  self : NativeLocalStoreOperation,
) -> Result[
  (
    @sqlite.Database,
    @filesystem.Root,
    @filesystem.NativeFileOwnership,
    @host.ClientPublicationClockConfirmation,
  ),
  NativeLocalStoreOperationIssue,
] {
  let receiver = self.receiver
  if !receiver.ready {
    return Err(receiver.primary.unwrap_or(StoreOperationUnavailable))
  }
  receiver
  .originals(receiver.library, false)
  .bind(pair => {
    let (host, original) = pair
    if original.combined_store_operation is Some(operation) &&
      !physical_equal(operation, self) {
      return Err(StoreOperationForeignOriginal)
    }
    host
    .observe_database_file_original()
    .map_err(issue => StoreOperationCapture(issue))
    .map(file => {
      original.combined_store_operation = Some(self)
      (
        host.database,
        host.session.root,
        { device: file.device, inode: file.inode, },
        host.publication_clocks,
      )
    })
  })
}

///|
/// Leave the command Journal open across a handoff in either direction.
/// Business Store return requires the execution and Store acknowledgements
/// already required for a deferred publication stop.
pub fn NativeLocalStoreOperation::return_captured_observation_store(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  if receiver.domain is StoreBusinessDomain(_) {
    return self
      .return_business_journal_route()
      .map_err(issue => StoreOperationCapture(issue))
      .bind(_ => self.close_checked())
  }
  guard !receiver.capture.read_operation.is_entered() else {
    return Err(StoreOperationUnavailable)
  }
  guard self.bridge is Some(bridge) else { return Ok(()) }
  if self.retry_scope_cleanup() is Err(issue) {
    return Err(issue)
  }
  match self.pending_scope() {
    Err(issue) => return Err(issue)
    Ok(true) => return Err(StoreOperationUnavailable)
    Ok(false) => ()
  }
  if receiver.capture.opening is JournalAcquired(host) &&
    host.database.matches_original_store_operation(bridge) {
    if host.database.return_borrowed_store_operation(bridge) is Err(issue) {
      return Err(StoreOperationSqlite(issue))
    }
  }
  self.close_checked()
}

///|
/// Close the bound original Journal only after its public Read callback has
/// returned. The capture keeps the same Host/Session for its later descriptor
/// cleanup; metadata is detached only after actual Database and return ACKs.
pub fn NativeLocalStoreOperation::close_captured_journal_database(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard !receiver.capture.read_operation.is_entered() else {
    return Err(StoreOperationUnavailable)
  }
  guard self.bridge is Some(bridge) else { return Ok(()) }
  match self.retry_scope_cleanup() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if receiver.capture.opening is JournalAcquired(host) &&
    host.database.matches_original_store_operation(bridge) {
    // The Publication borrower has already returned its Store and payloads.
    match bridge.enter_cleanup() {
      Err(issue) => return Err(StoreOperationSqlite(issue))
      Ok(_) => ()
    }
    let closed = match host.close_original_signing_attempts() {
      Err(issue) => Err(issue)
      Ok(_) => host.close_journal_database()
    }
    let returned = bridge.leave_store()
    if closed is Err(issue) {
      receiver.refuse(StoreOperationCapture(issue)) |> ignore
    }
    if returned is Err(issue) {
      receiver.refuse(StoreOperationSqlite(issue)) |> ignore
    }
    match (closed, returned) {
      (Ok(_), Ok(_)) => ()
      _ => return Err(receiver.primary.unwrap_or(StoreOperationUnavailable))
    }
  }
  self.close_checked()
}

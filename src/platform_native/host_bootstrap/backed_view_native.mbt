///|
/// Immutable transport DATA only, not a nominal child, loan, FD or permission.
/// The mapping window comes from this provider's actual original extent; the
/// smaller payload remains the Common child declaration. No address is exposed.
#derive(Eq, Debug)
pub(all) struct NativeBackedExtentTransport {
  source : String
  recipe : Bytes
  generation : Int64
  device : Int64
  inode : Int64
  capacity : Int64
  mapping_offset : Int64
  mapping_length : Int64
  payload_offset : Int64
  payload_length : Int64
  writable : Bool
}

///|
struct NativeBackedExecutionView[T, C] {
  loan : NativeBackedExecutionLoan[T, C]
  physical : PhysicalRegionView?
  mut closed : Bool
  mut domain : NativeBackedExecutionDomain[T, C]?
  mut domain_attempted : Bool
}

///|
pub(all) enum NativeBackedViewAcquisition[T, C] {
  Mapped(NativeBackedExecutionView[T, C])
  PendingView(NativeBackedExecutionView[T, C], NativeBackedExecutionIssue)
}

///|
fn[T, C] NativeHostBootstrap::require_region_child(
  self : NativeHostBootstrap[T],
  original : T,
  loan : NativeBackedExecutionLoan[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match self.require_current(original) {
    Err(issue) => return Err(Bootstrap(issue))
    Ok(_) => ()
  }
  if !physical_equal(loan.region.owner, self) ||
    !physical_equal(loan.child, child) ||
    loan.region.closed ||
    loan.physical_returned ||
    loan.settled {
    return Err(Bootstrap(ForeignOriginal))
  }
  if loan.region.closing {
    return Err(Bootstrap(Closing))
  }
  if loan.physical is Some(physical) &&
    native_region_operations is Some(operations) {
    let status = (operations.status)(physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  match
    @resources.check_backed_execution_delegation_current(
      loan.region.accounting,
      self,
      child,
      loan.accounting,
    ) {
    Err(issue) => Err(Accounting(issue))
    Ok(_) => Ok(())
  }
}

///|
pub fn[T, C] NativeHostBootstrap::project_backed_extent(
  self : NativeHostBootstrap[T],
  original : T,
  loan : NativeBackedExecutionLoan[T, C],
  child : C,
) -> Result[NativeBackedExtentTransport, NativeBackedExecutionIssue] {
  match self.require_region_child(original, loan, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if loan.transport is Some(transport) {
    return Ok(transport)
  }
  let (extent, access, _) = match
    @resources.backed_execution_delegation_description(
      loan.region.accounting,
      self,
      child,
      loan.accounting,
    ) {
    Err(issue) => return Err(Accounting(issue))
    Ok(value) => value
  }
  guard self.backing is Some(backing) &&
    loan.region.allocation.extent is Some(allocated) &&
    loan.physical is Some(physical) &&
    native_region_operations is Some(operations) else {
    return Err(Bootstrap(Unavailable))
  }
  let projection = (operations.project)(backing, allocated, physical)
  let status = (operations.projection_status)(projection)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  let recipe = (operations.projection_recipe)(projection)
  let generation = (operations.projection_scalar)(projection, 2)
  let capacity = (operations.projection_scalar)(projection, 3)
  let offset = (operations.projection_scalar)(projection, 4)
  let length = (operations.projection_scalar)(projection, 5)
  let writable = (operations.projection_scalar)(projection, 6)
  let allocation_offset = (operations.projection_scalar)(projection, 7)
  if generation != self.supplier.generation ||
    recipe != self.supplier.recipe ||
    capacity != self.supplier.bytes ||
    allocation_offset < 0L ||
    offset < allocation_offset ||
    offset - allocation_offset != extent.offset ||
    length != extent.length ||
    writable != (if access == @resources.ExclusiveWrite { 1L } else { 0L }) {
    return Err(Bootstrap(ForeignOriginal))
  }
  let transport : NativeBackedExtentTransport = {
    source: self.supplier.source,
    recipe,
    generation,
    device: (operations.projection_scalar)(projection, 0),
    inode: (operations.projection_scalar)(projection, 1),
    capacity,
    mapping_offset: offset,
    mapping_length: length,
    payload_offset: extent.payload_offset,
    payload_length: extent.payload_length,
    writable: access == @resources.ExclusiveWrite,
  }
  loan.transport = Some(transport)
  Ok(transport)
}

///|
/// Private trusted physical port, not worker admission. The caller retains its
/// original FD; mapping/header checks use the exact existing provider loan.
/// A post-map failure returns this same partial view. No automatic second map.
pub fn[T, C] NativeHostBootstrap::map_backed_view(
  self : NativeHostBootstrap[T],
  original : T,
  loan : NativeBackedExecutionLoan[T, C],
  child : C,
  fd : Int32,
) -> Result[NativeBackedViewAcquisition[T, C], NativeBackedExecutionIssue] {
  if fd < 0 {
    return Err(Bootstrap(Unavailable))
  }
  self.bind_original_view(original, loan, child, Some(fd))
}

///|
/// Bind the same original local loan without mapping or projecting transport.
pub fn[T, C] NativeHostBootstrap::view_backed_region_in_process(
  self : NativeHostBootstrap[T],
  original : T,
  loan : NativeBackedExecutionLoan[T, C],
  child : C,
) -> Result[NativeBackedViewAcquisition[T, C], NativeBackedExecutionIssue] {
  self.bind_original_view(original, loan, child, None)
}

///|
fn[T, C] NativeHostBootstrap::bind_original_view(
  self : NativeHostBootstrap[T],
  original : T,
  loan : NativeBackedExecutionLoan[T, C],
  child : C,
  fd : Int32?,
) -> Result[NativeBackedViewAcquisition[T, C], NativeBackedExecutionIssue] {
  match self.require_region_child(original, loan, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if loan.map_attempted {
    return Err(Bootstrap(AlreadyConsumed))
  }
  let (extent, _, _) = match
    @resources.backed_execution_delegation_description(
      loan.region.accounting,
      self,
      child,
      loan.accounting,
    ) {
    Err(issue) => return Err(Accounting(issue))
    Ok(value) => value
  }
  let physical = match loan.physical {
    Some(physical) => {
      guard self.backing is Some(backing) &&
        loan.region.allocation.extent is Some(allocated) &&
        native_region_operations is Some(operations) else {
        return Err(Bootstrap(Unavailable))
      }
      Some(
        match fd {
          Some(fd) =>
            (operations.map)(
              backing,
              allocated,
              physical,
              fd,
              extent.payload_offset,
              extent.payload_length,
            )
          None =>
            (operations.view_in_process)(
              backing,
              allocated,
              physical,
              extent.payload_offset,
              extent.payload_length,
            )
        },
      )
    }
    None => {
      guard fd is None else { return Err(Bootstrap(Unavailable)) }
      None
    }
  }
  loan.map_attempted = true
  let view : NativeBackedExecutionView[T, C] = {
    loan,
    physical,
    closed: false,
    domain: None,
    domain_attempted: false,
  }
  loan.view = Some(view)
  if physical is Some(physical) && native_region_operations is Some(operations) {
    let status = (operations.view_status)(physical)
    if status != 0 {
      return Ok(PendingView(view, Bootstrap(Physical(status))))
    }
  }
  Ok(Mapped(view))
}

///|
/// Same view cleanup is allowed after closing/stop. Success retires only this
/// mapping; it never closes the caller FD, returns the range or settles a child.
pub fn[T, C] NativeHostBootstrap::close_backed_view(
  self : NativeHostBootstrap[T],
  original : T,
  view : NativeBackedExecutionView[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !physical_equal(self.supplier.original, original) ||
    !physical_equal(view.loan.region.owner, self) ||
    !physical_equal(view.loan.child, child) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if view.closed {
    return Ok(())
  }
  if !(view.loan.view is Some(selected) && physical_equal(selected, view)) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if view.domain is Some(domain) && !domain.closed {
    return Err(Bootstrap(ReadersPending))
  }
  if view.physical is Some(physical) {
    guard self.backing is Some(backing) &&
      view.loan.region.allocation.extent is Some(extent) &&
      view.loan.physical is Some(loan) &&
      native_region_operations is Some(operations) else {
      return Err(Bootstrap(Unavailable))
    }
    let status = (operations.close_view)(backing, extent, loan, physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  view.closed = true
  Ok(())
}

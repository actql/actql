///|
// Opaque N-API bindings supplied by the installed Node SDK. No open or
// fallback is selected by loading the generated JS Host.
pub type CommandBackingPort

///|
extern "js" fn prepare_command_component_owner_ffi(
  port : CommandBackingPort,
  scratch : String,
  runtime_slot : Ref[Ref[Unit]?],
) -> CommandComponentOwner =
  #|(port, scratch, runtime_slot) => ({port: port, handle: port.component_owner_open(scratch), runtime_slot: runtime_slot})

///|
/// Only the installed SDK's selected physical port can supply this owner.
pub fn prepare_command_component_owner(
  port : CommandBackingPort,
  scratch : String,
) -> CommandComponentOwner {
  prepare_command_component_owner_ffi(port, scratch, Ref(None))
}

///|
extern "js" fn command_component_runtime_slot_ffi(
  owner : CommandComponentOwner,
) -> Ref[Ref[Unit]?] =
  #|(owner) => owner.runtime_slot

///|
fn command_component_runtime_slot(
  owner : CommandComponentOwner,
) -> Ref[Ref[Unit]?]? {
  Some(command_component_runtime_slot_ffi(owner))
}

///|
extern "js" fn close_command_component_owner_ffi(
  physical : CommandComponentOwner,
) -> Int32 =
  #|(physical) => physical.port.component_owner_close(physical.handle)

///|
/// The physical owner checks all outstanding component acknowledgments.
pub fn CommandComponentOwner::close_checked(
  self : CommandComponentOwner,
) -> Bool {
  close_command_component_owner_ffi(self) == 1
}

///|
fn default_command_backing_port() -> CommandBackingPort? {
  None
}

///|
priv type Backing

///|
priv type Extent

///|
extern "js" fn acquire_ffi(
  port : CommandBackingPort,
  bytes : Int64,
  generation : Int64,
  recipe : Bytes,
) -> Backing =
  #|(port, bytes, generation, recipe) => ({port: port, handle: port.backing_open(BigInt.asIntN(64, bytes), BigInt.asIntN(64, generation), recipe)})

///|
extern "js" fn status_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.backing_status(backing.handle)

///|
extern "js" fn control_bytes_ffi(backing : Backing) -> Int64 =
  #|(backing) => BigInt.asUintN(64, backing.port.backing_control_bytes(backing.handle))

///|
extern "js" fn claim_ffi(
  backing : Backing,
  generation : Int64,
  recipe : Bytes,
) -> Int32 =
  #|(backing, generation, recipe) => backing.port.backing_claim(backing.handle, BigInt.asIntN(64, generation), recipe)

///|
extern "js" fn allocate_in_process_domain_ffi(
  backing : Backing,
  bytes : Int64,
) -> Extent =
  #|(backing, bytes) => ({port: backing.port, handle: backing.port.extent_open(backing.handle, BigInt.asIntN(64, bytes))})

///|
extern "js" fn extent_status_ffi(extent : Extent) -> Int32 =
  #|(extent) => extent.port.extent_status(extent.handle)

///|
extern "js" fn retire_ffi(backing : Backing, extent : Extent) -> Int32 =
  #|(backing, extent) => backing.port.extent_close(backing.handle, extent.handle)

///|
extern "js" fn close_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.backing_close(backing.handle)

///|
extern "js" fn enter_scope_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.backing_enter(backing.handle)

///|
extern "js" fn leave_scope_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.backing_leave(backing.handle)

///|
priv type PhysicalRegionLoan

///|
extern "js" fn lend_region_in_process_ffi(
  backing : Backing,
  extent : Extent,
  offset : Int64,
  length : Int64,
  writable : Bool,
) -> PhysicalRegionLoan =
  #|(backing, extent, offset, length, writable) => ({port: backing.port, handle: backing.port.loan_open(backing.handle, extent.handle, BigInt.asIntN(64, offset), BigInt.asIntN(64, length), writable)})

///|
extern "js" fn region_status_ffi(loan : PhysicalRegionLoan) -> Int32 =
  #|(loan) => loan.port.loan_status(loan.handle)

///|
extern "js" fn return_region_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
) -> Int32 =
  #|(backing, extent, loan) => backing.port.loan_close(backing.handle, extent.handle, loan.handle)

///|
priv type PhysicalRegionView

///|
extern "js" fn view_region_in_process_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
  payload_offset : Int64,
  payload_length : Int64,
) -> PhysicalRegionView =
  #|(backing, extent, loan, payload_offset, payload_length) => ({port: backing.port, handle: backing.port.view_open(backing.handle, extent.handle, loan.handle, BigInt.asIntN(64, payload_offset), BigInt.asIntN(64, payload_length))})

///|
extern "js" fn view_status_ffi(view : PhysicalRegionView) -> Int32 =
  #|(view) => view.port.view_status(view.handle)

///|
extern "js" fn close_region_view_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
  view : PhysicalRegionView,
) -> Int32 =
  #|(backing, extent, loan, view) => backing.port.view_close(backing.handle, extent.handle, loan.handle, view.handle)

///|
priv type PhysicalExtentDomain

///|
extern "js" fn acquire_domain_ffi(
  view : PhysicalRegionView,
) -> PhysicalExtentDomain =
  #|(view) => ({port: view.port, handle: view.port.domain_open(view.handle)})

///|
extern "js" fn domain_status_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.domain_status(domain.handle)

///|
extern "js" fn transfer_domain_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.domain_transfer(domain.handle)

///|
extern "js" fn enter_domain_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.domain_enter(domain.handle)

///|
extern "js" fn leave_domain_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.domain_leave(domain.handle)

///|
extern "js" fn close_domain_ffi(
  view : PhysicalRegionView,
  domain : PhysicalExtentDomain,
) -> Int32 =
  #|(view, domain) => view.port.domain_close(view.handle, domain.handle)

///|
extern "js" fn prepare_bounded_read_context_ffi(
  domain : PhysicalExtentDomain,
  bytes : Int64,
) -> Int32 =
  #|(domain, bytes) => domain.port.read_prepare(domain.handle, BigInt.asIntN(64, bytes))

///|
extern "js" fn read_context_status_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_status(domain.handle)

///|
extern "js" fn enter_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_enter(domain.handle)

///|
extern "js" fn leave_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_leave(domain.handle)

///|
extern "js" fn close_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_close(domain.handle)

///|
extern "js" fn read_context_scope_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_scope(domain.handle)

///|
extern "js" fn checked_read_working_status_ffi(
  backing : Backing,
  domain : PhysicalExtentDomain,
  bytes : Int64,
) -> Int32 =
  #|(backing, domain, bytes) => backing.port.read_working_status(backing.handle, domain.handle, BigInt.asIntN(64, bytes))

///|
extern "js" fn prepare_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_prepare_unbounded(domain.handle)

///|
extern "js" fn read_context_entered_ffi(domain : PhysicalExtentDomain) -> Int32 =
  #|(domain) => domain.port.read_entered(domain.handle)

///|
extern "js" fn read_context_unentered_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 =
  #|(domain) => domain.port.read_unentered(domain.handle)

///|
extern "js" fn finish_failed_read_entry_cleanup_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 =
  #|(domain) => domain.port.read_finish_failed_entry(domain.handle)

///|
extern "js" fn read_context_cleanup_scope_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 =
  #|(domain) => domain.port.read_cleanup_scope(domain.handle)

///|
extern "js" fn read_cleanup_snapshot_ffi(
  domain : PhysicalExtentDomain,
  output : FixedArray[Int64],
  count : Int32,
) -> Int32 =
  #|(domain, output, count) => domain.port.read_cleanup_snapshot(domain.handle, output, count)

///|
extern "js" fn cleanup_observation_thread_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 =
  #|(domain) => domain.port.read_cleanup_thread(domain.handle)

///|
extern "js" fn domain_inventory_ffi(
  domain : PhysicalExtentDomain,
  output : FixedArray[Int64],
  count : Int32,
) -> Int32 =
  #|(domain, output, count) => domain.port.domain_inventory(domain.handle, output, count)

///|
extern "js" fn extent_work_ffi(
  backing : Backing,
  output : FixedArray[Int64],
  count : Int32,
) -> Int32 =
  #|(backing, output, count) => backing.port.extent_work(backing.handle, output, count)

///|
extern "js" fn read_context_supported_ffi(port : CommandBackingPort) -> Int32 =
  #|(port) => port.read_supported()

///|
extern "js" fn command_backing_control_scope_clear_ffi(
  port : CommandBackingPort,
) -> Int32 =
  #|(port) => port.control_scope_clear()

///|
extern "js" fn command_backing_control_necessary_bytes_ffi(
  port : CommandBackingPort,
  bytes : Int64,
) -> Int64 =
  #|(port, bytes) => BigInt.asUintN(64, port.backing_control_needed(BigInt.asIntN(64, bytes)))

///|
extern "js" fn acquire_fd_ffi(
  port : CommandBackingPort,
  fd : Int32,
  bytes : Int64,
  generation : Int64,
  recipe : Bytes,
) -> Backing =
  #|(port, fd, bytes, generation, recipe) => ({port: port, handle: port.backing_open_fd(fd, BigInt.asIntN(64, bytes), BigInt.asIntN(64, generation), recipe)})

///|
extern "js" fn rounded_bytes_ffi(backing : Backing, bytes : Int64) -> Int64 =
  #|(backing, bytes) => BigInt.asUintN(64, backing.port.backing_rounded_bytes(backing.handle, BigInt.asIntN(64, bytes)))

///|
extern "js" fn allocate_ffi(backing : Backing, bytes : Int64) -> Extent =
  #|(backing, bytes) => ({port: backing.port, handle: backing.port.extent_allocate(backing.handle, BigInt.asIntN(64, bytes))})

///|
extern "js" fn lend_region_ffi(
  backing : Backing,
  extent : Extent,
  offset : Int64,
  length : Int64,
  writable : Bool,
) -> PhysicalRegionLoan =
  #|(backing, extent, offset, length, writable) => ({port: backing.port, handle: backing.port.loan_open_transport(backing.handle, extent.handle, BigInt.asIntN(64, offset), BigInt.asIntN(64, length), writable)})

///|
priv type PhysicalRegionProjection

///|
extern "js" fn project_region_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
) -> PhysicalRegionProjection =
  #|(backing, extent, loan) => ({port: backing.port, handle: backing.port.projection_open(backing.handle, extent.handle, loan.handle)})

///|
extern "js" fn projection_status_ffi(
  projection : PhysicalRegionProjection,
) -> Int32 =
  #|(projection) => projection.port.projection_status(projection.handle)

///|
extern "js" fn projection_scalar_ffi(
  projection : PhysicalRegionProjection,
  ordinal : Int32,
) -> Int64 =
  #|(projection, ordinal) => BigInt.asUintN(64, projection.port.projection_scalar(projection.handle, ordinal))

///|
extern "js" fn projection_recipe_ffi(
  projection : PhysicalRegionProjection,
) -> Bytes =
  #|(projection) => projection.port.projection_recipe(projection.handle)

///|
extern "js" fn map_region_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
  fd : Int32,
  payload_offset : Int64,
  payload_length : Int64,
) -> PhysicalRegionView =
  #|(backing, extent, loan, fd, payload_offset, payload_length) => ({port: backing.port, handle: backing.port.view_map(backing.handle, extent.handle, loan.handle, fd, BigInt.asIntN(64, payload_offset), BigInt.asIntN(64, payload_length))})

///|
extern "js" fn execution_domain_page_bytes_ffi(
  port : CommandBackingPort,
) -> Int64 =
  #|(port) => BigInt.asUintN(64, port.page_bytes())

///|
extern "js" fn read_context_layout_bytes_ffi(
  port : CommandBackingPort,
) -> Int64 =
  #|(port) => BigInt.asUintN(64, port.read_context_bytes())

///|
extern "js" fn root_control_quote_ffi(
  backing : Backing,
  maximum_request : Int64,
  objects : Int64,
  include_context : Int32,
) -> Int64 =
  #|(backing, maximum_request, objects, include_context) => BigInt.asUintN(64, backing.port.root_control_quote(backing.handle, BigInt.asIntN(64, maximum_request), BigInt.asIntN(64, objects), include_context))

///|
extern "js" fn root_control_available_ffi(
  backing : Backing,
  bytes : Int64,
) -> Int32 =
  #|(backing, bytes) => backing.port.root_control_available(backing.handle, BigInt.asIntN(64, bytes))

///|
extern "js" fn prepare_root_control_ffi(
  backing : Backing,
  maximum_request : Int64,
  requests : Int64,
) -> Int32 =
  #|(backing, maximum_request, requests) => backing.port.root_control_prepare(backing.handle, BigInt.asIntN(64, maximum_request), BigInt.asIntN(64, requests))

///|
extern "js" fn extend_root_control_ffi(
  backing : Backing,
  maximum_request : Int64,
  requests : Int64,
) -> Int32 =
  #|(backing, maximum_request, requests) => backing.port.root_control_extend(backing.handle, BigInt.asIntN(64, maximum_request), BigInt.asIntN(64, requests))

///|
extern "js" fn enter_root_control_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.root_control_enter(backing.handle)

///|
extern "js" fn leave_root_control_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.root_control_leave(backing.handle)

///|
extern "js" fn close_root_control_ffi(backing : Backing) -> Int32 =
  #|(backing) => backing.port.root_control_close(backing.handle)

///|
extern "js" fn root_control_basis_maximum_ffi(backing : Backing) -> Int64 =
  #|(backing) => BigInt.asUintN(64, backing.port.root_control_maximum(backing.handle))

///|
extern "js" fn request_control_scope_ffi(
  backing : Backing,
  domain : PhysicalExtentDomain,
) -> Int32 =
  #|(backing, domain) => backing.port.root_control_scope(backing.handle, domain.handle)

///|
extern "js" fn root_control_generation_ffi(backing : Backing) -> Int64 =
  #|(backing) => BigInt.asUintN(64, backing.port.root_control_generation(backing.handle))

///|
extern "js" fn finish_root_control_cohort_ffi(
  backing : Backing,
  generation : Int64,
) -> Int64 =
  #|(backing, generation) => BigInt.asUintN(64, backing.port.root_control_finish(backing.handle, BigInt.asIntN(64, generation)))

///|
/// V8-owned MoonBit values are outside the C command backing allocator.
pub fn managed_allocator_geometry() -> (Int64, Int64, Int64, Int64, Int64)? {
  None
}

///|
pub fn has_managed_allocator_placement() -> Bool {
  false
}

///|
extern "js" fn command_copy_buffer_header_bytes_ffi(
  port : CommandBackingPort,
) -> Int64 =
  #|(port) => BigInt.asUintN(64, port.copy_buffer_header_bytes())

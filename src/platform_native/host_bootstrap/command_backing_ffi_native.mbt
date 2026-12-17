///|
enum CommandBackingPort {
  NativeCommandBacking
}

///|
let default_command_backing_port : CommandBackingPort? = Some(
  NativeCommandBacking,
)

///|
#borrow(recipe)
extern "C" fn native_acquire_ffi(
  bytes : Int64,
  generation : Int64,
  recipe : Bytes,
) -> Backing = "actql_bootstrap_acquire"

///|
fn acquire_ffi(
  _port : CommandBackingPort,
  bytes : Int64,
  generation : Int64,
  recipe : Bytes,
) -> Backing {
  native_acquire_ffi(bytes, generation, recipe)
}

///|
#borrow(backing)
extern "C" fn status_ffi(backing : Backing) -> Int32 = "actql_bootstrap_status"

///|
#borrow(backing)
extern "C" fn control_bytes_ffi(backing : Backing) -> Int64 = "actql_bootstrap_control_bytes"

///|
#borrow(backing, recipe)
extern "C" fn claim_ffi(
  backing : Backing,
  generation : Int64,
  recipe : Bytes,
) -> Int32 = "actql_bootstrap_claim"

///|
#borrow(backing)
extern "C" fn allocate_in_process_domain_ffi(
  backing : Backing,
  bytes : Int64,
) -> Extent = "actql_bootstrap_allocate_in_process_domain"

///|
#borrow(extent)
extern "C" fn extent_status_ffi(extent : Extent) -> Int32 = "actql_bootstrap_extent_status"

///|
#borrow(backing, extent)
extern "C" fn retire_ffi(backing : Backing, extent : Extent) -> Int32 = "actql_bootstrap_retire"

///|
#borrow(backing)
extern "C" fn close_ffi(backing : Backing) -> Int32 = "actql_bootstrap_close"

///|
#borrow(backing)
extern "C" fn enter_scope_ffi(backing : Backing) -> Int32 = "actql_bootstrap_enter_scope"

///|
#borrow(backing)
extern "C" fn leave_scope_ffi(backing : Backing) -> Int32 = "actql_bootstrap_leave_scope"

///|
#borrow(backing, extent)
extern "C" fn lend_region_in_process_ffi(
  backing : Backing,
  extent : Extent,
  offset : Int64,
  length : Int64,
  writable : Bool,
) -> PhysicalRegionLoan = "actql_bootstrap_lend_region_in_process"

///|
#borrow(loan)
extern "C" fn region_status_ffi(loan : PhysicalRegionLoan) -> Int32 = "actql_bootstrap_region_status"

///|
#borrow(backing, extent, loan)
extern "C" fn return_region_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
) -> Int32 = "actql_bootstrap_return_region"

///|
#borrow(backing, extent, loan)
extern "C" fn view_region_in_process_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
  payload_offset : Int64,
  payload_length : Int64,
) -> PhysicalRegionView = "actql_bootstrap_view_region_in_process"

///|
#borrow(view)
extern "C" fn view_status_ffi(view : PhysicalRegionView) -> Int32 = "actql_bootstrap_view_status"

///|
#borrow(backing, extent, loan, view)
extern "C" fn close_region_view_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
  view : PhysicalRegionView,
) -> Int32 = "actql_bootstrap_close_region_view"

///|
#borrow(view)
extern "C" fn acquire_domain_ffi(
  view : PhysicalRegionView,
) -> PhysicalExtentDomain = "actql_bootstrap_acquire_domain"

///|
#borrow(domain)
extern "C" fn domain_status_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_domain_status"

///|
#borrow(domain)
extern "C" fn transfer_domain_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_transfer_domain"

///|
#borrow(domain)
extern "C" fn enter_domain_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_enter_domain"

///|
#borrow(domain)
extern "C" fn leave_domain_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_leave_domain"

///|
#borrow(view, domain)
extern "C" fn close_domain_ffi(
  view : PhysicalRegionView,
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_close_domain"

///|
#borrow(domain)
extern "C" fn prepare_bounded_read_context_ffi(
  domain : PhysicalExtentDomain,
  bytes : Int64,
) -> Int32 = "actql_bootstrap_prepare_bounded_read_context"

///|
#borrow(domain)
extern "C" fn read_context_status_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_read_context_status"

///|
#borrow(domain)
extern "C" fn enter_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_enter_read_context"

///|
#borrow(domain)
extern "C" fn leave_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_leave_read_context"

///|
#borrow(domain)
extern "C" fn close_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_close_read_context"

///|
#borrow(domain)
extern "C" fn read_context_scope_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_read_context_scope"

///|
#borrow(backing, domain)
extern "C" fn checked_read_working_status_ffi(
  backing : Backing,
  domain : PhysicalExtentDomain,
  bytes : Int64,
) -> Int32 = "actql_bootstrap_checked_read_working_status"

///|
#borrow(domain)
extern "C" fn prepare_read_context_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_prepare_read_context"

///|
#borrow(domain)
extern "C" fn read_context_entered_ffi(domain : PhysicalExtentDomain) -> Int32 = "actql_bootstrap_read_context_entered"

///|
#borrow(domain)
extern "C" fn read_context_unentered_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_read_context_unentered"

///|
#borrow(domain)
extern "C" fn finish_failed_read_entry_cleanup_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_finish_failed_read_entry_cleanup"

///|
/// Cleanup-only observation of the same retained context after logical stop.
/// No current/entry/borrow/report or physical-retirement ACK is issued here.
#borrow(domain)
extern "C" fn read_context_cleanup_scope_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_read_context_cleanup_scope"

///|
#borrow(domain, output)
extern "C" fn read_cleanup_snapshot_ffi(
  domain : PhysicalExtentDomain,
  output : FixedArray[Int64],
  count : Int32,
) -> Int32 = "actql_bootstrap_read_cleanup_snapshot"

///|
#borrow(domain)
extern "C" fn cleanup_observation_thread_ffi(
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_read_cleanup_thread_current"

///|
#borrow(domain, output)
extern "C" fn domain_inventory_ffi(
  domain : PhysicalExtentDomain,
  output : FixedArray[Int64],
  count : Int32,
) -> Int32 = "actql_bootstrap_domain_inventory"

///|
#borrow(backing, output)
extern "C" fn extent_work_ffi(
  backing : Backing,
  output : FixedArray[Int64],
  count : Int32,
) -> Int32 = "actql_bootstrap_extent_work"

///|
extern "C" fn native_read_context_supported_ffi() -> Int32 = "actql_bootstrap_read_supported"

///|
fn read_context_supported_ffi(_port : CommandBackingPort) -> Int32 {
  native_read_context_supported_ffi()
}

///|
extern "C" fn native_command_backing_control_scope_clear_ffi() -> Int32 = "actql_bootstrap_control_scope_clear"

///|
fn command_backing_control_scope_clear_ffi(_port : CommandBackingPort) -> Int32 {
  native_command_backing_control_scope_clear_ffi()
}

///|
extern "C" fn native_command_backing_control_necessary_bytes_ffi(
  bytes : Int64,
) -> Int64 = "actql_bootstrap_command_backing_control_necessary_bytes"

///|
fn command_backing_control_necessary_bytes_ffi(
  _port : CommandBackingPort,
  bytes : Int64,
) -> Int64 {
  native_command_backing_control_necessary_bytes_ffi(bytes)
}

///|
#borrow(recipe)
extern "C" fn native_acquire_fd_ffi(
  fd : Int32,
  bytes : Int64,
  generation : Int64,
  recipe : Bytes,
) -> Backing = "actql_bootstrap_acquire_fd"

///|
fn acquire_fd_ffi(
  _port : CommandBackingPort,
  fd : Int32,
  bytes : Int64,
  generation : Int64,
  recipe : Bytes,
) -> Backing {
  native_acquire_fd_ffi(fd, bytes, generation, recipe)
}

///|
#borrow(backing)
extern "C" fn rounded_bytes_ffi(backing : Backing, bytes : Int64) -> Int64 = "actql_bootstrap_rounded_bytes"

///|
#borrow(backing)
extern "C" fn allocate_ffi(backing : Backing, bytes : Int64) -> Extent = "actql_bootstrap_allocate"

///|
#borrow(backing, extent)
extern "C" fn lend_region_ffi(
  backing : Backing,
  extent : Extent,
  offset : Int64,
  length : Int64,
  writable : Bool,
) -> PhysicalRegionLoan = "actql_bootstrap_lend_region"

///|
#borrow(backing, extent, loan)
extern "C" fn project_region_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
) -> PhysicalRegionProjection = "actql_bootstrap_project_region"

///|
#borrow(projection)
extern "C" fn projection_status_ffi(
  projection : PhysicalRegionProjection,
) -> Int32 = "actql_bootstrap_projection_status"

///|
#borrow(projection)
extern "C" fn projection_scalar_ffi(
  projection : PhysicalRegionProjection,
  ordinal : Int32,
) -> Int64 = "actql_bootstrap_projection_scalar"

///|
#borrow(projection)
extern "C" fn projection_recipe_ffi(
  projection : PhysicalRegionProjection,
) -> Bytes = "actql_bootstrap_projection_recipe"

///|
#borrow(backing, extent, loan)
extern "C" fn map_region_ffi(
  backing : Backing,
  extent : Extent,
  loan : PhysicalRegionLoan,
  fd : Int32,
  payload_offset : Int64,
  payload_length : Int64,
) -> PhysicalRegionView = "actql_bootstrap_map_region"

///|
extern "C" fn native_execution_domain_page_bytes_ffi() -> Int64 = "actql_bootstrap_page_bytes"

///|
fn execution_domain_page_bytes_ffi(_port : CommandBackingPort) -> Int64 {
  native_execution_domain_page_bytes_ffi()
}

///|
extern "C" fn native_read_context_layout_bytes_ffi() -> Int64 = "actql_bootstrap_read_context_layout_bytes"

///|
fn read_context_layout_bytes_ffi(_port : CommandBackingPort) -> Int64 {
  native_read_context_layout_bytes_ffi()
}

///|
#borrow(backing)
extern "C" fn root_control_quote_ffi(
  backing : Backing,
  maximum_request : Int64,
  objects : Int64,
  include_context : Int32,
) -> Int64 = "actql_bootstrap_root_control_quote"

///|
#borrow(backing)
extern "C" fn root_control_available_ffi(
  backing : Backing,
  bytes : Int64,
) -> Int32 = "actql_bootstrap_root_control_available"

///|
#borrow(backing)
extern "C" fn prepare_root_control_ffi(
  backing : Backing,
  maximum_request : Int64,
  requests : Int64,
) -> Int32 = "actql_bootstrap_prepare_root_control"

///|
#borrow(backing)
extern "C" fn extend_root_control_ffi(
  backing : Backing,
  maximum_request : Int64,
  requests : Int64,
) -> Int32 = "actql_bootstrap_extend_root_control"

///|
#borrow(backing)
extern "C" fn enter_root_control_ffi(backing : Backing) -> Int32 = "actql_bootstrap_enter_root_control"

///|
#borrow(backing)
extern "C" fn leave_root_control_ffi(backing : Backing) -> Int32 = "actql_bootstrap_leave_root_control"

///|
#borrow(backing)
extern "C" fn close_root_control_ffi(backing : Backing) -> Int32 = "actql_bootstrap_close_root_control"

///|
#borrow(backing)
extern "C" fn root_control_basis_maximum_ffi(backing : Backing) -> Int64 = "actql_bootstrap_root_control_basis_maximum"

///|
#borrow(backing, domain)
extern "C" fn request_control_scope_ffi(
  backing : Backing,
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_request_control_scope"

///|
#borrow(backing)
extern "C" fn root_control_generation_ffi(backing : Backing) -> Int64 = "actql_bootstrap_root_control_generation"

///|
#borrow(backing)
extern "C" fn finish_root_control_cohort_ffi(
  backing : Backing,
  generation : Int64,
) -> Int64 = "actql_bootstrap_finish_root_control_cohort"

///|
priv enum NativeBootstrapFfi {
  NativeBootstrapFfi
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn inventory(
  _self,
  domain,
  output,
  count,
) {
  domain_inventory_ffi(domain, output, count)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn cleanup_thread(
  _self,
  domain,
) {
  cleanup_observation_thread_ffi(domain)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn cleanup_snapshot(
  _self,
  domain,
  output,
  count,
) {
  read_cleanup_snapshot_ffi(domain, output, count)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn acquire(_self, view) {
  acquire_domain_ffi(view)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn status(_self, domain) {
  domain_status_ffi(domain)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn transfer(
  _self,
  domain,
) {
  transfer_domain_ffi(domain)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn enter(_self, domain) {
  enter_domain_ffi(domain)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn leave(_self, domain) {
  leave_domain_ffi(domain)
}

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn close(
  _self,
  view,
  domain,
) {
  close_domain_ffi(view, domain)
}

///|
#borrow(process, domain)
extern "C" fn process_region_returned_ffi(
  process : @physical_handles.PhysicalProcessRegion,
  domain : PhysicalExtentDomain,
) -> Int32 = "actql_bootstrap_process_region_returned"

///|
impl NativeDomainOperations for NativeBootstrapFfi with fn process_returned(
  _self,
  process,
  domain,
) {
  process_region_returned_ffi(process, domain)
}

///|
let native_domain_operations : &NativeDomainOperations? = Some(
  NativeBootstrapFfi as &NativeDomainOperations,
)

///|
impl NativeReadOperations for NativeBootstrapFfi with fn supported(_self, port) {
  read_context_supported_ffi(port)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn prepare(_self, domain) {
  prepare_read_context_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn prepare_bounded(
  _self,
  domain,
  bytes,
) {
  prepare_bounded_read_context_ffi(domain, bytes)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn status(_self, domain) {
  read_context_status_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn entered(_self, domain) {
  read_context_entered_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn unentered(
  _self,
  domain,
) {
  read_context_unentered_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn enter(_self, domain) {
  enter_read_context_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn leave(_self, domain) {
  leave_read_context_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn close(_self, domain) {
  close_read_context_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn cleanup_failed_entry(
  _self,
  domain,
) {
  finish_failed_read_entry_cleanup_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn scope(_self, domain) {
  read_context_scope_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn cleanup_scope(
  _self,
  domain,
) {
  read_context_cleanup_scope_ffi(domain)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn working_status(
  _self,
  backing,
  domain,
  bytes,
) {
  checked_read_working_status_ffi(backing, domain, bytes)
}

///|
impl NativeReadOperations for NativeBootstrapFfi with fn request_control_scope(
  _self,
  backing,
  domain,
) {
  request_control_scope_ffi(backing, domain)
}

///|
let native_read_operations : &NativeReadOperations? = Some(
  NativeBootstrapFfi as &NativeReadOperations,
)

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn basis_maximum(
  _self,
  backing,
) {
  root_control_basis_maximum_ffi(backing)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn quote(
  _self,
  backing,
  maximum_request,
  objects,
  include_context,
) {
  root_control_quote_ffi(backing, maximum_request, objects, include_context)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn available(
  _self,
  backing,
  bytes,
) {
  root_control_available_ffi(backing, bytes)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn prepare(
  _self,
  backing,
  maximum_request,
  requests,
) {
  prepare_root_control_ffi(backing, maximum_request, requests)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn grow(
  _self,
  backing,
  maximum_request,
  requests,
) {
  extend_root_control_ffi(backing, maximum_request, requests)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn enter(
  _self,
  backing,
) {
  enter_root_control_ffi(backing)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn leave(
  _self,
  backing,
) {
  leave_root_control_ffi(backing)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn close(
  _self,
  backing,
) {
  close_root_control_ffi(backing)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn generation(
  _self,
  backing,
) {
  root_control_generation_ffi(backing)
}

///|
impl NativeRootControlOperations for NativeBootstrapFfi with fn finish_cohort(
  _self,
  backing,
  generation,
) {
  finish_root_control_cohort_ffi(backing, generation)
}

///|
let native_root_control_operations : &NativeRootControlOperations? = Some(
  NativeBootstrapFfi as &NativeRootControlOperations,
)

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn acquire(
  _self,
  port,
  bytes,
  generation,
  recipe,
) {
  acquire_ffi(port, bytes, generation, recipe)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn acquire_fd(
  _self,
  port,
  fd,
  bytes,
  generation,
  recipe,
) {
  acquire_fd_ffi(port, fd, bytes, generation, recipe)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn status(
  _self,
  backing,
) {
  status_ffi(backing)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn control_bytes(
  _self,
  backing,
) {
  control_bytes_ffi(backing)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn claim(
  _self,
  backing,
  generation,
  recipe,
) {
  claim_ffi(backing, generation, recipe)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn round_bytes(
  _self,
  backing,
  bytes,
) {
  rounded_bytes_ffi(backing, bytes)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn allocate(
  _self,
  backing,
  bytes,
) {
  allocate_ffi(backing, bytes)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn allocate_domain(
  _self,
  backing,
  bytes,
) {
  allocate_in_process_domain_ffi(backing, bytes)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn extent_status(
  _self,
  extent,
) {
  extent_status_ffi(extent)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn retire(
  _self,
  backing,
  extent,
) {
  retire_ffi(backing, extent)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn close(
  _self,
  backing,
) {
  close_ffi(backing)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn enter(
  _self,
  backing,
) {
  enter_scope_ffi(backing)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn leave(
  _self,
  backing,
) {
  leave_scope_ffi(backing)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn control_clear(
  _self,
  port,
) {
  command_backing_control_scope_clear_ffi(port)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn control_necessary_bytes(
  _self,
  port,
  bytes,
) {
  command_backing_control_necessary_bytes_ffi(port, bytes)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn page_bytes(
  _self,
  port,
) {
  execution_domain_page_bytes_ffi(port)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn read_context_bytes(
  _self,
  port,
) {
  read_context_layout_bytes_ffi(port)
}

///|
impl NativeBackingOperations for NativeBootstrapFfi with fn extent_work(
  _self,
  backing,
  output,
  count,
) {
  extent_work_ffi(backing, output, count)
}

///|
let native_backing_operations : &NativeBackingOperations? = Some(
  NativeBootstrapFfi as &NativeBackingOperations,
)

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn lend(
  _self,
  backing,
  extent,
  offset,
  length,
  writable,
) {
  lend_region_ffi(backing, extent, offset, length, writable)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn lend_in_process(
  _self,
  backing,
  extent,
  offset,
  length,
  writable,
) {
  lend_region_in_process_ffi(backing, extent, offset, length, writable)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn status(_self, loan) {
  region_status_ffi(loan)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn release(
  _self,
  backing,
  extent,
  loan,
) {
  return_region_ffi(backing, extent, loan)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn view_in_process(
  _self,
  backing,
  extent,
  loan,
  payload_offset,
  payload_length,
) {
  view_region_in_process_ffi(
    backing, extent, loan, payload_offset, payload_length,
  )
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn map(
  _self,
  backing,
  extent,
  loan,
  fd,
  payload_offset,
  payload_length,
) {
  map_region_ffi(backing, extent, loan, fd, payload_offset, payload_length)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn view_status(
  _self,
  view,
) {
  view_status_ffi(view)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn close_view(
  _self,
  backing,
  extent,
  loan,
  view,
) {
  close_region_view_ffi(backing, extent, loan, view)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn project(
  _self,
  backing,
  extent,
  loan,
) {
  project_region_ffi(backing, extent, loan)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn projection_status(
  _self,
  projection,
) {
  projection_status_ffi(projection)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn projection_recipe(
  _self,
  projection,
) {
  projection_recipe_ffi(projection)
}

///|
impl NativeRegionOperations for NativeBootstrapFfi with fn projection_scalar(
  _self,
  projection,
  ordinal,
) {
  projection_scalar_ffi(projection, ordinal)
}

///|
let native_region_operations : &NativeRegionOperations? = Some(
  NativeBootstrapFfi as &NativeRegionOperations,
)

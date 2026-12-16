///|
// The ordinary native client uses its already selected command backing.
enum CommandBackingPort {
  NativeCommandBacking
}

///|
fn default_command_backing_port() -> CommandBackingPort? {
  Some(NativeCommandBacking)
}

///|
priv type Backing

///|
priv type Extent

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
priv type PhysicalRegionLoan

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
priv type PhysicalRegionView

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
priv type PhysicalExtentDomain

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
priv type PhysicalRegionProjection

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
extern "C" fn managed_value_layout_ffi(field : Int32) -> Int64 = "actql_bootstrap_managed_value_layout"

///|
/// Exact public header sizes for the selected runtime: object header, UTF16
/// unit and String terminator, reference-containing value-array header, pointer.
/// Array wrapper/element lowering and the whole live envelope stay separate.
pub fn native_managed_value_layout() -> (Int64, Int64, Int64, Int64, Int64) {
  (
    managed_value_layout_ffi(0),
    managed_value_layout_ffi(1),
    managed_value_layout_ffi(2),
    managed_value_layout_ffi(3),
    managed_value_layout_ffi(4),
  )
}

///|
pub fn managed_allocator_geometry() -> (Int64, Int64, Int64, Int64, Int64)? {
  Some(native_managed_value_layout())
}

///|
pub fn has_managed_allocator_placement() -> Bool {
  true
}

///|
fn command_copy_buffer_header_bytes_ffi(_port : CommandBackingPort) -> Int64 {
  managed_value_layout_ffi(0)
}

///|
/// The executable's command owner binds the Runtime in the native loader.
fn command_component_runtime_slot(
  _owner : CommandComponentOwner,
) -> Ref[Ref[Unit]?]? {
  None
}

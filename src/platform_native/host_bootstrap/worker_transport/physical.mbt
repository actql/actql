///|
type PhysicalLiveChannel

///|
pub using @physical_handles {type PhysicalProcessRegion}

///|
#borrow(channel)
pub extern "C" fn bind_live_child_ffi(
  channel : PhysicalLiveChannel,
  child : Int32,
) -> Int32 = "actql_bootstrap_bind_live_child"

///|
#borrow(channel)
pub extern "C" fn live_channel_status_ffi(
  channel : PhysicalLiveChannel,
) -> Int32 = "actql_bootstrap_live_channel_status"

///|
#borrow(channel)
pub extern "C" fn bind_live_span_ffi(
  channel : PhysicalLiveChannel,
  nonce : Int64,
  offset : Int64,
  bytes : Int64,
) -> Int32 = "actql_bootstrap_bind_live_span"

///|
#borrow(channel)
pub extern "C" fn live_vm_current_ffi(channel : PhysicalLiveChannel) -> Int32 = "actql_bootstrap_live_vm_current"

///|
#borrow(channel)
pub extern "C" fn live_baseline_bytes_ffi(
  channel : PhysicalLiveChannel,
  ordinal : Int32,
) -> Int64 = "actql_bootstrap_live_baseline_bytes"

///|
#borrow(channel)
pub extern "C" fn retire_live_channel_metadata_ffi(
  channel : PhysicalLiveChannel,
) -> Int32 = "actql_bootstrap_retire_live_channel_metadata"

///|
#borrow(record)
pub extern "C" fn process_region_status_ffi(
  record : PhysicalProcessRegion,
) -> Int32 = "actql_bootstrap_process_region_status"

///|
#borrow(record)
pub extern "C" fn prepared_process_region_descriptor_ffi(
  record : PhysicalProcessRegion,
) -> Int32 = "actql_bootstrap_prepared_process_region_descriptor"

///|
#borrow(record)
pub extern "C" fn abandon_process_region_ffi(
  record : PhysicalProcessRegion,
) -> Int32 = "actql_bootstrap_abandon_prepared_process_region"

///|
#borrow(record)
pub extern "C" fn retire_process_region_ffi(
  record : PhysicalProcessRegion,
  child : Int32,
) -> Int32 = "actql_bootstrap_retire_stopped_process_region"

///|
#borrow(channel)
pub extern "C" fn match_live_channel_descriptors_ffi(
  channel : PhysicalLiveChannel,
  read_fd : Int32,
  write_fd : Int32,
) -> Int32 = "actql_bootstrap_match_live_channel_descriptors"

///|
#borrow(domain)
pub extern "C" fn capture_live_channel_ffi(
  domain : @physical_handles.PhysicalExtentDomain,
  child : Int32,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> PhysicalLiveChannel = "actql_bootstrap_capture_live_channel"

///|
#borrow(domain)
pub extern "C" fn prepare_live_channel_ffi(
  domain : @physical_handles.PhysicalExtentDomain,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> PhysicalLiveChannel = "actql_bootstrap_prepare_live_channel"

///|
#borrow(view, domain)
pub extern "C" fn capture_process_region_ffi(
  view : @physical_handles.PhysicalRegionView,
  domain : @physical_handles.PhysicalExtentDomain,
  descriptor : Int32,
) -> PhysicalProcessRegion = "actql_bootstrap_capture_process_region"

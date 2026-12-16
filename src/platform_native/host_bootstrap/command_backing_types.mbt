///|
priv type Backing

///|
priv type PhysicalRegionView

///|
priv type Extent

///|
priv struct NativeBackingOperations {
  acquire : (CommandBackingPort, Int64, Int64, Bytes) -> Backing
  acquire_fd : (CommandBackingPort, Int32, Int64, Int64, Bytes) -> Backing
  status : (Backing) -> Int32
  control_bytes : (Backing) -> Int64
  claim : (Backing, Int64, Bytes) -> Int32
  round_bytes : (Backing, Int64) -> Int64
  allocate : (Backing, Int64) -> Extent
  allocate_domain : (Backing, Int64) -> Extent
  extent_status : (Extent) -> Int32
  retire : (Backing, Extent) -> Int32
  close : (Backing) -> Int32
  enter : (Backing) -> Int32
  leave : (Backing) -> Int32
  control_clear : (CommandBackingPort) -> Int32
  control_necessary_bytes : (CommandBackingPort, Int64) -> Int64
  page_bytes : (CommandBackingPort) -> Int64
  read_context_bytes : (CommandBackingPort) -> Int64
  extent_work : (Backing, FixedArray[Int64], Int32) -> Int32
}

///|
priv type PhysicalRegionLoan

///|
priv type PhysicalRegionProjection

///|
priv struct NativeRegionOperations {
  lend : (Backing, Extent, Int64, Int64, Bool) -> PhysicalRegionLoan
  lend_in_process : (Backing, Extent, Int64, Int64, Bool) -> PhysicalRegionLoan
  status : (PhysicalRegionLoan) -> Int32
  release : (Backing, Extent, PhysicalRegionLoan) -> Int32
  view_in_process : (Backing, Extent, PhysicalRegionLoan, Int64, Int64) -> PhysicalRegionView
  map : (Backing, Extent, PhysicalRegionLoan, Int32, Int64, Int64) -> PhysicalRegionView
  view_status : (PhysicalRegionView) -> Int32
  close_view : (Backing, Extent, PhysicalRegionLoan, PhysicalRegionView) -> Int32
  project : (Backing, Extent, PhysicalRegionLoan) -> PhysicalRegionProjection
  projection_status : (PhysicalRegionProjection) -> Int32
  projection_recipe : (PhysicalRegionProjection) -> Bytes
  projection_scalar : (PhysicalRegionProjection, Int32) -> Int64
}

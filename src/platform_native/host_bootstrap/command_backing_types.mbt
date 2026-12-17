///|
priv type Backing

///|
type PhysicalRegionView = @physical_handles.PhysicalRegionView

///|
priv type Extent

///|
priv trait NativeBackingOperations {
  fn acquire(Self, CommandBackingPort, Int64, Int64, Bytes) -> Backing
  fn acquire_fd(Self, CommandBackingPort, Int32, Int64, Int64, Bytes) -> Backing
  fn status(Self, Backing) -> Int32
  fn control_bytes(Self, Backing) -> Int64
  fn claim(Self, Backing, Int64, Bytes) -> Int32
  fn round_bytes(Self, Backing, Int64) -> Int64
  fn allocate(Self, Backing, Int64) -> Extent
  fn allocate_domain(Self, Backing, Int64) -> Extent
  fn extent_status(Self, Extent) -> Int32
  fn retire(Self, Backing, Extent) -> Int32
  fn close(Self, Backing) -> Int32
  fn enter(Self, Backing) -> Int32
  fn leave(Self, Backing) -> Int32
  fn control_clear(Self, CommandBackingPort) -> Int32
  fn control_necessary_bytes(Self, CommandBackingPort, Int64) -> Int64
  fn page_bytes(Self, CommandBackingPort) -> Int64
  fn read_context_bytes(Self, CommandBackingPort) -> Int64
  fn extent_work(Self, Backing, FixedArray[Int64], Int32) -> Int32
}

///|
priv type PhysicalRegionLoan

///|
priv type PhysicalRegionProjection

///|
priv trait NativeRegionOperations {
  fn lend(Self, Backing, Extent, Int64, Int64, Bool) -> PhysicalRegionLoan
  fn lend_in_process(Self, Backing, Extent, Int64, Int64, Bool) -> PhysicalRegionLoan
  fn status(Self, PhysicalRegionLoan) -> Int32
  fn release(Self, Backing, Extent, PhysicalRegionLoan) -> Int32
  fn view_in_process(Self, Backing, Extent, PhysicalRegionLoan, Int64, Int64) -> PhysicalRegionView
  fn map(Self, Backing, Extent, PhysicalRegionLoan, Int32, Int64, Int64) -> PhysicalRegionView
  fn view_status(Self, PhysicalRegionView) -> Int32
  fn close_view(Self, Backing, Extent, PhysicalRegionLoan, PhysicalRegionView) -> Int32
  fn project(Self, Backing, Extent, PhysicalRegionLoan) -> PhysicalRegionProjection
  fn projection_status(Self, PhysicalRegionProjection) -> Int32
  fn projection_recipe(Self, PhysicalRegionProjection) -> Bytes
  fn projection_scalar(Self, PhysicalRegionProjection, Int32) -> Int64
}

///|
extern "C" fn managed_allocator_field(field : Int32) -> Int64 = "actql_native_managed_allocator_field"

///|
pub fn managed_allocator_geometry() -> (Int64, Int64, Int64, Int64, Int64)? {
  Some(
    (
      managed_allocator_field(0),
      managed_allocator_field(1),
      managed_allocator_field(2),
      managed_allocator_field(3),
      managed_allocator_field(4),
    ),
  )
}

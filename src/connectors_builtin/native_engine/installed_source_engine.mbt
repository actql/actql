///|
/// Lend the source implementation for the adopted registration. The caller
/// still owns the selected library path and the lifetime of the Read.
pub fn installed_native_source_engine(
  registration : String,
) -> ((String) -> @source.ResidentSourcePhysical?)? {
  if registration != @physical.duckdb_source_compute_capability.name {
    return None
  }
  Some(path => {
    @library.load_library(path)
    .to_option()
    .map(@source.native_resident_source_physical)
  })
}

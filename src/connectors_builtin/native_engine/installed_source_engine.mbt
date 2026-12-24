///|
/// The registered Source lends its receiving bound and physical reader.
/// The caller retains the selected library path and the lifetime of the Read.
pub struct RegisteredNativeSourceEngine {
  registration : String
  query_max_rows : Int32
  load : (String) -> @source.ResidentSourcePhysical?
  admit_query_planning : (Json) -> RegisteredNativeQueryPlanning?
  select_query : (
    Int32,
    @source.ResidentSourceConfiguration,
    @planning.QueryRequirement,
    @planning.QueryEvidenceContracts,
    RegisteredNativeQueryPlanning?,
  ) -> Result[
    (@local.ClientInstalledCaptureCapacity, @source.ResidentPhysicalSourceInput),
    RegisteredNativeQueryIssue,
  ]
}

///|
let registered_native_source_engine : RegisteredNativeSourceEngine = {
  registration: @physical.duckdb_source_compute_capability.name,
  query_max_rows: @physical.capture_receipt_row_bound(),
  load: path => {
    @library.load_library(path)
    .to_option()
    .map(@source.native_resident_source_physical)
  },
  admit_query_planning: wire => {
    @physical.check_installed_duckdb_planning(wire).map(original => {
      original,
    })
  },
  select_query: select_registered_native_query,
}

///|
pub fn installed_native_source_engine(
  registration : String,
) -> RegisteredNativeSourceEngine? {
  if registration != registered_native_source_engine.registration {
    return None
  }
  Some(registered_native_source_engine)
}

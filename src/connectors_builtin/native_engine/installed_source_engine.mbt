///|
/// The registered Source lends its receiving bound and physical reader.
/// The caller retains the selected library path and the lifetime of the Read.
pub struct RegisteredNativeSourceEngine {
  registration : String
  connector_id : String
  binding_cid : (@source.ResidentSourceConfiguration) -> String?
  read_review_binding : (
    @source.ResidentSourceConfiguration,
    RegisteredNativeQueryReceive,
    RegisteredNativeQueryPlanning?,
  ) -> (String, String, Json, Json)
  query_receive : (RegisteredNativeComputeSettings) -> RegisteredNativeQueryReceive
  load : (String) -> @source.ResidentSourcePhysical?
  admit_query_planning : (Json) -> RegisteredNativeQueryPlanning?
  select_query : (
    Int32,
    @source.ResidentSourceConfiguration,
    @planning.QueryRequirement,
    @planning.QueryEvidenceContracts,
    RegisteredNativeQueryPlanning?,
    RegisteredNativeQueryReceive,
  ) -> Result[
    (@local.ClientInstalledCaptureCapacity, @source.ResidentPhysicalSourceInput),
    RegisteredNativeQueryIssue,
  ]
}

///|
let registered_native_source_engine : RegisteredNativeSourceEngine = {
  registration: @physical.duckdb_source_compute_capability.name,
  connector_id: "duckdb",
  binding_cid: registered_source_binding_cid,
  read_review_binding: registered_source_review_binding,
  query_receive: registered_native_query_receive,
  load: path => {
    @library.load_library(path)
    .to_option()
    .map(@source.native_resident_source_physical)
  },
  admit_query_planning: wire => {
    @physical.check_installed_duckdb_planning(wire).map(original => {
      original,
      review: wire,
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

///|
fn registered_source_binding_cid(
  source : @source.ResidentSourceConfiguration,
) -> String? {
  let physical : Json = {
    "database": Json::string(source.database_path),
    "schema": Json::string(source.database_schema),
    "table": Json::string(source.table),
  }
  Some(
    @canonical.cid_value(
      @canonical.from_json(physical, 16, 4, 65536, data_keys=true),
      65536,
      16,
      4,
    ) catch {
      _ => return None
    },
  )
}

///|
fn registered_source_review_binding(
  source : @source.ResidentSourceConfiguration,
  receive : RegisteredNativeQueryReceive,
  planning : RegisteredNativeQueryPlanning?,
) -> (String, String, Json, Json) {
  let hex = (value : String) => {
    let bytes = @utf8.encode(value)
    let out = StringBuilder(capacity=bytes.length() * 2)
    for byte in bytes {
      let text = byte.to_hex()
      if text.length() == 1 {
        out.write_char('0')
      }
      out.write_string(text)
    }
    out.to_string()
  }
  (
    "local-database",
    source.database_path,
    {
      "version": Json("actql-installed-duckdb-target/0.1"),
      "database": Json(source.database_path),
      "schema": Json(source.database_schema),
      "table": Json(source.table),
      "utf8_hex": {
        "database": Json(hex(source.database_path)),
        "schema": Json(hex(source.database_schema)),
        "table": Json(hex(source.table)),
      },
    },
    {
      "transportLimits": {
        "maxRows": Json(receive.original.physical.max_rows),
        "maxCells": Json(receive.original.physical.max_cells),
        "maxTransportBytes": Json(receive.original.received_bytes),
        "maxChunkRows": Json(receive.original.transport.max_rows),
        "maxChunkBytes": Json(receive.original.transport.max_bytes),
        "memoryBytes": Json(source.memory_bytes.to_double()),
      },
      "acquisitionPlanning": planning.map_or(Json::null(), original => {
        original.review
      }),
    },
  )
}

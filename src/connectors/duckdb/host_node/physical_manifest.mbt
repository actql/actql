///|
/// DuckDB's Node adapter uses the same portable manifest admission as the
/// standard Host bridge. Only object snapshotting and Store I/O remain in JS.
pub fn physical_manifest_admit(
  version : String,
  schema_contract_cid : String,
  view_contract_cid : String,
  codec_contract_cid : String,
  row_count : Int32,
  chunk_cids : Array[String],
  chunk_byte_lengths : Array[Int64],
  chunk_row_counts : Array[Int32],
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Array[String] {
  match
    @manifest.admit(
      version, schema_contract_cid, view_contract_cid, codec_contract_cid, row_count,
      chunk_cids, chunk_byte_lengths, chunk_row_counts, max_chunks, max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => ["ok", ..@manifest.projection(value)]
    Err(InvalidManifest) => ["error", "invalid"]
    Err(ManifestLimit) => ["error", "limit"]
    Err(CountOverflow) => ["error", "overflow"]
    Err(RowCountMismatch) => ["error", "row-count"]
  }
}

///|
pub fn physical_representation_contracts(
  fields_frame : String,
  storage_order : Array[Int32],
  max_contract_bytes : Int32,
) -> Array[String] {
  match
    @manifest.admit_contracts(fields_frame, storage_order, max_contract_bytes) {
    Ok(value) => ["ok", ..@manifest.contract_projection(value)]
    Err(InvalidManifest) => ["error", "invalid"]
    Err(ManifestLimit) => ["error", "limit"]
    Err(CountOverflow) => ["error", "overflow"]
    Err(RowCountMismatch) => ["error", "row-count"]
  }
}

///|
#export_name("physicalManifestAdmit")
pub fn physical_manifest_admit__js(
  js_arg_0 : String,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : Int32,
  js_arg_5 : FixedArray[String],
  js_arg_6 : FixedArray[Int64],
  js_arg_7 : FixedArray[Int32],
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int64,
) -> FixedArray[String] {
  let js_boundary_export_result = physical_manifest_admit(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    js_arg_10,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("physicalRepresentationContracts")
pub fn physical_representation_contracts__js(
  js_arg_0 : String,
  js_arg_1 : FixedArray[Int32],
  js_arg_2 : Int32,
) -> FixedArray[String] {
  let js_boundary_export_result = physical_representation_contracts(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

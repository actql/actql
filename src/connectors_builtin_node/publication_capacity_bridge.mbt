///|
/// Four-field physical size projection; no contract or execution authority.
#export_name("strategyResultPublicationContractByteBounds")
pub fn strategy_result_publication_contract_byte_bounds(
  input_relation_cids : FixedArray[String],
  max_schema_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> FixedArray[Int32] {
  @publication.result_publication_contract_byte_bounds(
    input_relation_cids[:],
    max_schema_bytes,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
#export_name("strategyOrdinaryPublicationFrontierByteBounds")
pub fn strategy_ordinary_publication_frontier_byte_bounds(
  request : @publication.PublicationContract,
  result_count : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> FixedArray[Int32] {
  @publication.ordinary_publication_frontier_byte_bounds(
    request, result_count, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("strategyOrdinaryPublicationManifestByteBound")
pub fn strategy_ordinary_publication_manifest_byte_bound(
  request : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Int32 {
  @publication.ordinary_publication_manifest_byte_bound(
    request, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
pub fn strategy_ordinary_publication_receipt_byte_bound(
  admission : @publication.RunPublicationAdmission,
  request : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  normalization : @publication.RunEvidenceValue,
  binding_names : Array[String],
  binding_digests : Array[String],
  sources : Array[@publication.RunEvidenceValue],
  models : Array[@publication.RunEvidenceValue],
  barriers : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Int32 {
  @publication.ordinary_publication_receipt_byte_bound(
    admission, request, invocation, observation, normalization, binding_names, binding_digests,
    sources, models, barriers, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("strategyOrdinaryPublicationReceiptByteBound")
pub fn strategy_ordinary_publication_receipt_byte_bound__js(
  js_arg_0 : @publication.RunPublicationAdmission,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : @publication.PublicationContract,
  js_arg_3 : @publication.RunEvidenceValue,
  js_arg_4 : @publication.RunEvidenceValue,
  js_arg_5 : FixedArray[String],
  js_arg_6 : FixedArray[String],
  js_arg_7 : FixedArray[@publication.RunEvidenceValue],
  js_arg_8 : FixedArray[@publication.RunEvidenceValue],
  js_arg_9 : FixedArray[String],
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
) -> Int32 {
  let js_boundary_export_result = strategy_ordinary_publication_receipt_byte_bound(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    js_arg_10,
    js_arg_11,
    js_arg_12,
  )
  js_boundary_export_result
}

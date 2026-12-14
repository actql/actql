///|
pub fn[Issue] Store::observe_original_result_status(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _namespace_id : String,
  _scope : String,
  _run_definition_cid : String,
  _name : String,
  _at : String,
  _limits : @publication.CommittedPublicationLimits,
  _admit : (NativeCommittedResult) -> Result[Unit, Issue],
) -> Result[
  Result[(@publication.PublicationContract, String, String)?, Issue],
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::observe_publication_payload_facts(
  _self : Store,
  _bindings : Array[@publication.PublicationContract],
  _binding_schema_wires : Array[String],
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

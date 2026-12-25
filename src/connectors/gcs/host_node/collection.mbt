// Typed Connector DATA projection. Common's original StoreCommandBinding and
// installed ReferenceIssuer remain the sole admission/custody receiver.

///|
#export_name("gcsCollectionBinding")
pub fn gcs_collection_binding(
  project : String,
  bucket : String,
  prefix : String,
  target_ref : String,
  resource_kind : String,
  catalog_cid : String,
  installation_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@catalog.ObjectCollectionBinding, @catalog.ObjectCollectionIssue] {
  @catalog.prepare_object_collection_binding(
    project,
    bucket,
    prefix,
    target_ref,
    resource_kind,
    catalog_cid,
    installation_cid,
    { max_bytes, max_nodes, max_depth, },
  )
}

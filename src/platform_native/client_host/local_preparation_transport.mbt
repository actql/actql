///|
// A private crypto derivation, not a public grant or identity domain. Use the
// already authenticated epoch key and original adoption/Store binding. Missing
// custody never creates a replacement key. The AES key is never disclosed.
fn local_preparation_raw_key_preimage(
  adoption_cid : String,
  store_binding : String,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  local_adoption_record([
    ("adoption_cid", adoption_cid),
    ("domain", "actql-native-local-preparation-raw-key/0.1"),
    ("store_binding", store_binding),
  ])
}

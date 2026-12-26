///|
#derive(Eq)
pub(all) struct RunReferenceFacts {
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
}

///|
pub fn wire_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for i in 7..<71 {
    match value[i] {
      'a'..<='f' | '0'..<='9' => ()
      _ => return false
    }
  }
  true
}

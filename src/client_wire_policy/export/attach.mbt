///|
extern "js" fn wire_run_reference(
  value : WireValue,
  read : (String, String, String) -> @policy.RunReferenceFacts,
) -> @policy.RunReferenceFacts = "(value, read) => read(value.namespaceId, value.authorityScopeCid, value.runDefinitionCid)"

///|
fn run_reference_facts(value : WireValue) -> @policy.RunReferenceFacts {
  wire_run_reference(value, (
    namespace_id,
    authority_scope_cid,
    run_definition_cid,
  ) => { namespace_id, authority_scope_cid, run_definition_cid, })
}

///|
extern "js" fn wire_field(value : WireValue, key : String) -> WireValue = "(value, key) => value[key]"

///|
extern "js" fn missing_attachment() -> WireValue = "() => undefined"

///|
extern "js" fn rejected_attachment(kind : String) -> WireValue = "kind => ({kind})"

///|
extern "js" fn accepted_attachment(admission : WireValue) -> WireValue = "admission => ({kind: 'admitted', admission})"

///|
#export_name("admitAttachReference")
pub fn admit_attach_reference(
  value : WireValue,
  check_shape : (WireValue) -> Bool,
) -> WireValue {
  if check_shape(value) {
    value
  } else {
    missing_attachment()
  }
}

///|
#export_name("admitAttachedRun")
pub fn admit_attached_run(
  value : WireValue,
  selected : WireValue,
  requested : WireValue,
  check_shape : (WireValue, WireValue) -> Bool,
) -> WireValue {
  if !check_shape(value, selected) {
    return rejected_attachment("invalid")
  }
  if run_reference_facts(wire_field(value, "ref")) !=
    run_reference_facts(requested) {
    return rejected_attachment("foreign")
  }
  accepted_attachment(value)
}

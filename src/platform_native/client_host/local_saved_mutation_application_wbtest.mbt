///|
test "only the common signed mutation envelope lends its saved row" {
  let wire =
    #|{"version":"actql-installed-salesforce-record-recovery/0.1","binding":{"siteBindingCid":"site"},"member":{"effectId":"Update","memberIndex":0,"kind":"update","resource":"Account","mappingRef":"mapping:fixture","mappingCid":"mapping"},"requests":[{"request":"dispatch/physical-request","target":"original-target"}]}
  let recovery : @installed_effect.InstalledEffectMutationRecovery = {
    site_binding_version: "actql-installed-salesforce-effect-binding/0.1",
    generation_version: "actql-installed-salesforce-effect-generation/0.1",
    envelope_version: "actql-installed-salesforce-record-recovery/0.1",
    kind: "salesforce-record-requests",
    binding_fields: Map([]),
    writes: [],
  }
  let input : NativeRegisteredEffectRecoveryRead = {
    selected_effect: {
      invocation_cid: "invocation",
      effect_id: "Update",
      kind: "update",
      binding_cid: "site",
      capability_cid: "capability",
      target: "connector://fixture/Account",
      mapping: "mapping:fixture",
      mapping_cid: "mapping",
    },
    recovery: {
      kind: recovery.kind,
      observation_cid: "sha256:" + @sha.text_hex(wire).unwrap(),
      wire,
    },
    rows: [
      {
        source_index: 0,
        dispatch_key_cid: "dispatch",
        guard_version_cid: None,
      },
    ],
    after_value_wire: _ => None,
    after_value: _ => None,
    preview_wire: "",
    wire_limits: native_checkpoint_limits(),
    checked_preview: () => None,
    bind_profile: _ => Err(CustodyLost),
    current: () => true,
    reserve: (_, _) => false,
  }
  let requests = registered_mutation_saved_requests(
    recovery,
    "Account",
    input,
    (_, _) => true,
  ).unwrap()
  assert_eq(
    @decode.element_at(requests, 0).bind(installed_mutation_recovery_row),
    Some(("dispatch/physical-request", Some("original-target"))),
  )
  let old = { ..input.recovery, kind: "salesforce-named-catalog", }
  let spent = Ref(false)
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..input, recovery: old, },
      (_, _) => {
        spent.val = true
        false
      },
    )
    is Err(CustodyLost),
  )
  assert_false(spent.val)
  let tampered = {
    ..input.recovery,
    wire: wire.replace(old="physical-request", new="different-request"),
  }
  assert_true(
    registered_mutation_saved_requests(
      recovery,
      "Account",
      { ..input, recovery: tampered, },
      (_, _) => true,
    )
    is Err(CustodyLost),
  )
}

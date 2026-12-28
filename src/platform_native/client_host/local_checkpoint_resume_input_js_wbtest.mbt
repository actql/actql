///|
test "ReadAccess preparation keeps the approved Mapping and Account" {
  let account_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"effect","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["account"]},"operation":{"any_of":["effect"]},"exclusions":[]},{"entry_id":"read","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["account"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(account_wire).unwrap()
  let revoked = @authorization.admit_account_configuration_json(
    account_wire.replace(old="\"delegate\"", new="\"deny\""),
  ).unwrap()
  assert_eq(revoked.account_id(), account.account_id())
  let visible = (current : @authorization.AdmittedAccountConfiguration) => {
    target_read_preparation_account(account.configuration_cid(), current).map(admitted => {
      original_read_resource_visibility(
        Some(@authorization.AccountDecisionMemo::new(admitted)),
        "owner",
        preparing_effect=true,
      )("site", "account")
    })
  }
  assert_true(visible(account) is Ok(true))
  assert_true(visible(revoked) is Err(Journal(AuthorizationDenied)))

  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    native_client_effect_fixture_document +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let intent_cid = @host.client_submitted_intent_cid(intent)
  let environment_cid = @checked.checking_environment_cid(
    native_client_effect_fixture_environment(),
  )
  let original = native_client_effect_fixture_preparation(intent)
  assert_true(
    confirm_target_read_effect_preparation(
      intent_cid, environment_cid, original,
    )
    is Ok(_),
  )

  // The independently admitted version has the same selector, target and
  // writable schema with a different authenticated Mapping CID.
  let fixture = @json.parse(native_client_effect_fixture_environment_wire)
  guard fixture is Object(fields) &&
    fields["mapping_contracts"] is Array([Object(mapping)]) else {
    fail("Expected the original Effect fixture Mapping")
  }
  mapping["version"] = Json::string("fixture-revision-2")
  mapping["mapping_contract_cid"] = Json::string(
    "sha256:0a23a31227996392ddaeff5d379476bf96d9d4ff451f3510e920dbaf3c51ae59",
  )
  let foreign_evidence = "sha256:89319e7444e67334098e52efa08a0e594f8c1685f86d39c3949441841a84691b"
  fields["evidence_bundle_cid"] = Json::string(foreign_evidence)
  let wire = @canonical.stringify_value(
    @canonical.from_json(fixture, 8192, 64, 65536),
    65536,
    8192,
    64,
  )
  let foreign_environment = @host.admit_client_check_environment(
    wire,
    foreign_evidence,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let foreign = prepare_native_client_submitted_program(
    intent,
    foreign_environment,
    None,
    [],
    @host.client_standard_effect_computation_limits(),
  ).unwrap()
  assert_true(
    confirm_target_read_effect_preparation(intent_cid, environment_cid, foreign)
    is Err(Journal(ForeignRun)),
  )
}

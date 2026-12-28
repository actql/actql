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
  let foreign_evidence = "sha256:2bdf75849eeac0a4b81683f9965f0ba763d155cb663cd118ff0765ae2a2cca94"
  let foreign_environment = @host.admit_client_check_environment(
    native_client_effect_fixture_environment_wire
    .replace(old="salesforce-v1", new="salesforce-v2")
    .replace(
      old="sha256:fb9ba256deb659155010fa77843ee9ea9324b57d77aaf59942eddf64a0559c3f",
      new="sha256:dd2ca4265d06823df0dc050839a7c7eb8f556a93b62cb8b8d52fc1626b769e85",
    )
    .replace(
      old="sha256:e6433204cceaa8b4fc712f099bb6da00dd1b280990f8064978c42a686f602f0e",
      new=foreign_evidence,
    ),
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

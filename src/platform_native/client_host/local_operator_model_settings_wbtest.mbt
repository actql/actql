///|
test "Operator Model authorization selects only an installed original" {
  let wire =
    #|{"version":"actql-config/0.1","account_config":"account.json","native":{"local":{"account_id":"operator","principal":"operator","connection":"local","state_parent":"/test/local","state_name":"host","managed_root":"/test/local","sqlite_library":"/test/libsqlite.dylib","signature_library":"/test/libcrypto.dylib","submission_ttl_ms":60000,"journal_record_limit":8,"journal_snapshot_bytes":8388608,"installation_files":["model-authorization.json"],"model_authorization_file":"model-authorization.json"}}}
  let selected = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, wire),
  )
  assert_eq(selected.model_authorization_file, Some("model-authorization.json"))
  let missing = wire.replace(old="[\"model-authorization.json\"]", new="[]")
  assert_eq(
    try {
      admit_native_local_operator_settings(
        native_local_operator_settings_cursor(None, missing),
      )
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    },
    "LocalModelAuthorizationOriginalNotSelected",
  )
  assert_true(selected.upstream_model_outputs is None)
  let configured = wire.replace(
    old="\"model_authorization_file\":",
    new="\"upstream_model_outputs\":",
  )
  let output = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, configured),
  )
  assert_eq(output.upstream_model_outputs, Some("model-authorization.json"))
  let missing_output = configured.replace(
    old="[\"model-authorization.json\"]",
    new="[]",
  )
  assert_eq(
    try {
      admit_native_local_operator_settings(
        native_local_operator_settings_cursor(None, missing_output),
      )
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    },
    "LocalModelOutputPolicyOriginalNotSelected",
  )
}

///|
fn model_operator_settings_fixture() -> (String, (String) -> String) {
  let portable =
    #|{"task_id":"model-task:portable.v1","provider_id":"models/portable","credential_installation":"portable-key.json","installation_revision":"portable-revision.json","configuration_contract":"portable-contract.json","response_profile":"portable-profile.json","response_profile_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}
  let files =
    #|["model-profile.json","model-execution.json","model-policy.json","portable-key.json","portable-revision.json","portable-contract.json","portable-profile.json"]
  let wire =
    #|{"version":"actql-config/0.1","account_config":"account.json","native":{"local":{"account_id":"operator","principal":"operator","connection":"local","state_parent":"/test/local","state_name":"host","managed_root":"/test/local","sqlite_library":"/test/libsqlite.dylib","signature_library":"/test/libcrypto.dylib","submission_ttl_ms":60000,"journal_record_limit":8,"journal_snapshot_bytes":8388608,"installation_files":["placeholder.json"]}}}
  let configured = fn(items) {
    wire.replace_all(
      old="[\"placeholder.json\"]",
      new=files + ",\"model_http_installations\":[" + items + "]",
    )
  }
  (portable, configured)
}

///|
test "Operator adoption keeps registered Task policy originals separate from portable installations" {
  let item =
    #|{"transport":"registered_sdk","task_id":"model-task:registered.v1","provider_id":"models/registered","response_profile":"model-profile.json","response_profile_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","execution_file":"model-execution.json","run_policy_file":"model-policy.json"}
  let (portable, configured) = model_operator_settings_fixture()
  let parse = fn(wire : String) raise NativeLocalOperatorSettingsIssue {
    admit_native_local_operator_settings(
      native_local_operator_settings_cursor(None, wire),
    )
  }
  let registered = parse(configured(item))
  assert_true(registered.model_http_installations is None)
  let settings = parse(configured(item + "," + portable))
  assert_eq(settings.selected_model_installation_count(), 2)
  let original = settings.model_registered_sdk_installations.unwrap()[0]
  assert_eq(
    (original.task_id, original.provider_id, original.policy_file),
    ("model-task:registered.v1", "models/registered", "model-policy.json"),
  )
  let limits = @host.client_local_model_task_limits().bodies
  let selection = settings.selected_model_configurations(limits).unwrap()
  assert_true(selection[0].files is PortableModelFiles(_))
  assert_false(selection[0].system_ca_only)
  assert_true(
    selection[1].files
    is RegisteredModelFiles("model-profile.json", "model-task:registered.v1"),
  )
  assert_eq(selection[1].execution, Some("model-execution.json"))
  let workerd = settings
    .selected_model_configurations(limits, system_ca_only=true)
    .unwrap()
  assert_true(workerd[0].system_ca_only)
  assert_false(workerd[1].system_ca_only)
  assert_eq(selection[1].policy, Some("model-policy.json"))

  for
    (wire, expected) in [
      (
        configured(
          item.replace(old="\"model-policy.json\"", new="\"unselected.json\""),
        ),
        "LocalModelHttpOriginalNotSelected",
      ),
      (
        configured(
          item.replace(
            old="\"model-policy.json\"",
            new="\"model-execution.json\"",
          ),
        ),
        "LocalModelHttpOriginalNotSelected",
      ),
      (
        configured(
          item.replace(old=",\"run_policy_file\":\"model-policy.json\"", new=""),
        ),
        "LocalModelHttpOriginalNotSelected",
      ),
      (
        configured(
          item.replace(
            old="\"transport\":",
            new="\"credential_installation\":\"portable-key.json\",\"transport\":",
          ),
        ),
        "InvalidLocalModelHttpInstallation",
      ),
      (
        configured(
          item +
          "," +
          portable.replace(
            old="model-task:portable.v1",
            new="model-task:registered.v1",
          ),
        ),
        "InvalidLocalModelHttpInstallation",
      ),
    ] {
    let refused = try {
      ignore(parse(wire))
      "accepted"
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    }
    assert_eq(refused, expected)
  }
}

///|
fn risk_operator_settings_original() -> String {
  let (portable, configure) = model_operator_settings_fixture()
  configure(
    portable.replace(
      old="model-task:portable.v1",
      new="model-task:risk-score.v1",
    ),
  )
}

///|
test "one submitted Model Program selects the adopted route before dispatch and operator recovery" {
  let original = risk_operator_settings_original()
  let installed = fn() raise {
    admit_native_local_operator_settings(
      native_local_operator_settings_cursor(None, original),
    ).model_http_installations.unwrap()
  }
  let profile = @environment.install_model_mock_profile(
    @host.client_local_model_task_limits(),
  ).unwrap()
  let no_project : (@environment.ModelMockProfile?, Array[String])? = None
  let unregistered = native_local_model_registrations(no_project, [])
  assert_true(
    unregistered.pure_route(http_available=true, registered_available=false)
    is None,
  )
  assert_true(
    unregistered.effect_route(Some(1), http_available=true)
    is Err(ModelWorkUnavailable),
  )
  for
    (kind, count) in [
      (@local.Pure, 1),
      (@local.Effect, 1),
      (@local.Effect, 2),
      (@local.Effect, 3),
    ] {
    let (environment, wire) = file_model_program(count, kind)
    let prepare = fn(wire : String) raise {
      let intent = @host.prepare_client_submitted_intent(wire, 65536, 65536, 64).unwrap()
      let prepared = prepare_native_client_submitted_program(
        intent,
        environment,
        None,
        [],
        @host.client_standard_effect_computation_limits(),
      ).unwrap()
      let actual = match native_client_submitted_preparation(prepared) {
        Computation(program) => {
          assert_eq(
            @host.prepared_client_composed_infer_count(program),
            Some(1),
          )
          (@local.Pure, [])
        }
        EffectComputation(program) => {
          let occurrences = @host.prepared_client_effect_infer_occurrences(
            program,
          ).unwrap()
          assert_eq(
            @host.prepared_client_effect_infer_count(program),
            Some(count),
          )
          assert_eq(occurrences.length(), count)
          let positions = []
          for occurrence in occurrences {
            assert_true(
              @host.client_infer_occurrence_matches_effect(occurrence, program),
            )
            let position = @host.client_infer_occurrence_coordinates(occurrence)
            assert_false(positions.contains(position))
            positions.push(position)
          }
          (@local.Effect, positions)
        }
      }
      (intent, actual)
    }
    let (submitted, (start, positions)) = prepare(wire)
    let (cold, (restored, restored_positions)) = prepare(
      @host.client_submitted_intent_wire(submitted),
    )
    assert_eq(
      @host.client_submitted_intent_cid(cold),
      @host.client_submitted_intent_cid(submitted),
    )
    assert_eq(start, kind)
    assert_eq(restored, start)
    assert_eq(restored_positions, positions)
    let mock = Some((Some(profile), ["model-task:risk-score.v1"]))
    let http = installed()
    let cold_http = installed()
    for
      (tasks, live, reopened, expected) in [
        (mock, [], [], MockRoute),
        (None, http, cold_http, OperatorRoute),
        (
          mock,
          http,
          cold_http,
          if kind == @local.Pure {
            OperatorRoute
          } else {
            ConflictingRegistrations
          },
        ),
      ] {
      let current = native_local_model_registrations(tasks, live[:])
      assert_eq(current.select(start), expected)
      if start == @local.Effect {
        let selection = current.effect_route(
          Some(positions.length()),
          http_available=true,
        )
        if expected is ConflictingRegistrations {
          guard selection is Err(ModelRegistrationConflict as issue) else {
            fail("expected a registration conflict")
          }
          assert_eq(
            issue.submission_refusal(),
            Some(("ClientProgramUnsupported", "implementation_limit")),
          )
        } else {
          assert_eq(selection.unwrap(), Some(expected))
        }
        assert_true(
          current.effect_route(Some(0), http_available=false) is Ok(None),
        )
        assert_true(
          current.effect_route(None, http_available=true)
          is Err(PreparationRequired),
        )
      }
      let recover = native_local_model_registrations(tasks, reopened[:])
      assert_eq(recover.select(restored), expected)
      match expected {
        OperatorRoute => {
          let retained = recover.resume_http(restored).unwrap()
          assert_eq(retained.length(), 1)
          assert_eq(retained[0].task_id, live[0].task_id)
          assert_eq(
            retained[0].response_profile_cid,
            live[0].response_profile_cid,
          )
        }
        MockRoute | ConflictingRegistrations =>
          assert_true(
            recover.resume_http(restored) is Err(SavedModelGraphUnavailable),
          )
      }
    }
  }
}

///|
#cfg(target="js")
test "no approval loan cannot bypass conflicting HTTP and Mock Effect registrations" {
  let original = risk_operator_settings_original()
  let installed = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, original),
  ).model_http_installations.unwrap()
  let (first, calls) = native_file_effect_model_demand_fixture(2)
  guard first._retained_models[0].provider is MockModel(profile, _) else {
    fail("expected the original Mock provider")
  }
  let registrations = native_local_model_registrations(
    Some((Some(profile), ["model-task:risk-score.v1"])),
    installed[:],
  )
  let (environment, _) = file_model_program(2, @local.Effect)
  let inputs : NativeRegisteredEffectInputs = {
    prepared: first.materials.prepared,
    project_selection: None,
    project_listings: None,
    installed_environment: None,
    sites: None,
    store_lookup: Ok(None),
    protocols: None,
    direct: None,
    ordered: [],
  }
  let (path, sources, originals) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    check_funded_adoption_settings_read(journal, issue, originals)
    // Both submission ports check the route before requesting approval.
    // Even observing no HTTP loan for the Mock work cannot grant a route.
    let loan = journal
      .with_original_read(_ => {
        journal.submitted_effect_model_approval_in_original_read(
          environment,
          first,
          inputs,
          None,
        )
      })
      .unwrap()
    assert_true(loan is Ok(None))
    let count = @host.prepared_client_effect_infer_count(inputs.prepared)
    assert_eq(count, Some(2))
    guard registrations.effect_route(count, http_available=true)
      is Err(ModelRegistrationConflict as refusal) else {
      fail("expected the original registration conflict")
    }
    assert_eq(
      refusal.submission_refusal(),
      Some(("ClientProgramUnsupported", "implementation_limit")),
    )
    assert_true(
      registrations.resume_http(@local.Effect)
      is Err(SavedModelGraphUnavailable),
    )
    assert_eq(calls.val, 0)
  })
}

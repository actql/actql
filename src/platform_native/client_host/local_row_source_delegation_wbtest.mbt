///|
#cfg(target="js")
fn row_source_policy_inputs(
  prepared : @host.PreparedClientProgram,
  declaration : @rows.RowDeclaration,
  site : NativeLocalSiteSourceAuthority?,
  calls : Ref[Int32],
  whole : Bool,
) -> NativeLocalManagedFileSources {
  let (selection, limits) = relation_work_capacity_inputs()
  let provider = @row_file.prepare_native_relation_file_provider(
    declaration, selection, limits,
  ).unwrap()
  let sources : NativeLocalSiteSources = {
    collections: [],
    describe: _ => None,
    read: _ => {
      calls.val += 1
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
    read_keyed: _ => {
      calls.val += 1
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
  let authority = site.unwrap_or({
    connection: declaration.connector_id,
    account: None,
    standard_account: None,
    file_locator: Some((selection.directory, selection.name)),
  })
  let reference = declaration.views[0].source_ref
  if whole {
    let assets = @host.client_local_product_assets()
    let contracts = @local.prepare_installed_sequence_contracts(
      assets.registry,
      assets.values,
      Some(assets.fragment),
      None,
    ).unwrap()
    let source = @host.prepare_client_source_acquisition(prepared, 0, 0).unwrap()
    let page = limits.page
    let capacity = @local.prepare_installed_whole_source_capacity(
      prepared,
      source,
      declaration,
      contracts,
      @local.installed_row_input_policy(
        page.max_rows,
        page.max_bytes,
        page.max_nodes,
        page.max_depth,
        page.max_rows,
      ),
      Some(provider.capacity()),
    ).unwrap()
    return WholeSet(
      [
        {
          source_ref: reference,
          contract_cid: declaration.views[0].view_cid,
          authority: Some(authority),
          provider: Some(provider.capacity()),
          read: Some(sources.read),
          declaration: Some(declaration),
          capacity,
        },
      ],
      None,
    )
  }
  let (_, _, acquisition) = relation_snapshot_fixture_input(
    prepared, declaration,
  )
  Query(
    [
      {
        input: ReadRows({
          source_ref: reference,
          authority,
          site: Some(sources),
          declaration,
          acquisition,
        }),
      },
    ],
    None,
  )
}

///|
#cfg(target="js")
fn row_source_policy_settings(
  source_ref : String,
  authority : String,
) -> LocalHostSettings raise {
  let selection : Json = {
    "source_ref": Json::string(source_ref),
    "answering_authorities": [Json::string(authority)],
  }
  let text = source_authority_operator_fixture(
      entries=Some(selection.stringify()),
    )
    .replace(old="\"cli\"", new="\"actql-remote-host\"")
    .replace(old="[\"source.json\"]", new="[\"source.json\",\"site.json\"]")
  admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, text),
  )
}

///|
#cfg(target="js")
fn row_source_policy_fixture(
  http : Bool,
) -> (@rows.RowDeclaration, Bytes, String?) {
  let (declaration, source, scope) = if http {
    let declaration = relation_snapshot_fixture_declaration()
    let view = declaration.views[0]
    let profile : Json = {
      "name": "fixture",
      "queryAliases": [
        {
          "name": "fixture.records",
          "sourceRef": Json::string(view.source_ref),
          "sourceViewContractCid": Json::string(view.view_cid),
          "schemaContractCid": Json::string(view.carrier_schema_cid),
        },
      ],
    }
    let selected : Json = {
      "kind": "https_site",
      "profile_wire": Json::string(profile.stringify()),
      "site_file": "site.json",
    }
    (declaration, selected, None)
  } else {
    let connection = "native-file-fixture"
    let entry =
      #|{"views":[{"resource":"records","resource_kind":"record","schema":{"id":{"type":"string","nullable":false},"value":{"type":"number","nullable":false}}}],"data":[{"resource":"records","items_path":["items"],"key_path":["key"],"primary_identity":"id"}]}
    let catalog = "{\"connections\":{\"native-file-fixture\":" + entry + "}}"
    let file = "/fixture/records.json"
    let (_, declaration, _, scope) = local_native_file_source_declaration(
      connection, "local-file", catalog, entry, file,
    ).unwrap()
    let selected : Json = {
      "kind": "declared_file",
      "connections": "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"native-file-fixture\":{\"connector\":\"local-file\"}}}",
      "catalog": Json::string(catalog),
      "data_file": Json::string(file),
    }
    (declaration, selected, Some(scope))
  }
  let config : Json = {
    "version": "actql-config/0.1",
    "native": { "source": source },
  }
  (declaration, @utf8.encode(config.stringify()), scope)
}

///|
#cfg(target="js")
async fn check_row_source_decisions(
  http~ : Bool,
  whole~ : Bool = false,
) -> Unit {
  let (declaration, config, scope_cid) = row_source_policy_fixture(http)
  let prepared = relation_snapshot_fixture_program(declaration)
  let view = declaration.views[0]
  let connection = if http { "fixture-site" } else { declaration.connector_id }
  let read = (connection, view.resource)
  let (capture, close, scope, wire) = open_source_policy_https_test(
    prepared,
    read=Some(read),
  )
  defer close()
  let current = Ref(@utf8.encode(wire))
  let changed = @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\""))
  let settings = row_source_policy_settings(view.source_ref, "host-policy")
  let (_, epoch) = capture
    .with_original_read(host => {
      host.session.operator_settings = Some(
        (settings, "environment.json", "evidence.json"),
      )
      capture
      .issue_configured_https_epoch_in_original_read(
        "operator",
        current.val,
        1000.0,
      )
      .unwrap()
    })
    .unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "source-read",
  ).unwrap()
  let request = prepare_native_local_values_submission_identity(
    prepared, scope, reference,
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    source_policy_compilation(prepared, scope),
    "local",
    reference.request_id,
    "1970-01-01T00:00:01.002Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let site : NativeLocalSiteSourceAuthority? = if http {
    Some({
      connection,
      account: Some(
        @authorization.admit_account_configuration_json(
          wire.replace(old="\"delegate\"", new="\"allow\""),
        ).unwrap(),
      ),
      standard_account: None,
      file_locator: None,
    })
  } else {
    None
  }
  let calls = Ref(0)
  let rows = row_source_policy_inputs(prepared, declaration, site, calls, whole)
  let sources = settings.admit_source_originals("config.json", name => {
    guard name == "source.json" else { fail("Unexpected Source configuration") }
    config
  })
  let installation : NativeLocalRowReadSelection = {
    bindings: sources.row_read_bindings.unwrap(),
    manifest_cid: capture
    .with_original_read(host => host.session.settings.manifest_cid)
    .unwrap(),
  }
  let binding = scope_cid.unwrap_or(installation.manifest_cid)
  let plan : NativeLocalSourceDecisionPlan = {
    rows,
    held_plan: None,
    bindings: Some(installation),
  }
  let tuple : @authorization.AccessTuple = {
    principal: "operator",
    connection,
    resource: view.resource,
    operation: "read",
  }
  let answers = Ref(0)
  let sends = Ref(0)
  let publications = Ref(0)
  let original = rows
    .row_acquisition_original(0, (0, 0, 0), tuple, installation)
    .unwrap()
  assert_eq(original.whole_input, whole)
  assert_eq(original.source_ref, view.source_ref)
  assert_eq(original.physical_binding_cid, binding)
  assert_eq(
    original.read_tuple_cid,
    @host.client_source_acquisition_read_tuple_cid(tuple).unwrap(),
  )
  let other : NativeLocalRowReadBinding = if http {
    SiteView("site.json", view.view_cid, "sha256:" + "b".repeat(64))
  } else {
    FileView("/elsewhere", "records.json", view.view_cid, binding)
  }
  let foreign = { ..installation, bindings: Map([(view.source_ref, other)]), }
  assert_true(
    rows.row_acquisition_original(0, (0, 0, 0), tuple, foreign) is None,
  )
  let subject_cid = @host.client_source_acquisition_subject_cid(original).unwrap()
  let revoked = row_source_policy_settings(view.source_ref, "different-policy")
  let session = capture.with_original_read(host => host.session).unwrap()
  let withdrawn = @utf8.encode(wire.replace(old="\"delegate\"", new="\"deny\""))
  let no_port = capture
    .with_original_read(_ => {
      capture.source_read_refusal(
        @authorization.admit_account_configuration_json(wire).unwrap(),
        "operator",
        "actql-remote-host",
        rows,
      )
    })
    .unwrap()
  assert_eq(no_port, Some(@authorization.DELEGATION_UNAVAILABLE_CODE))
  for
    scenario in [
      "allow", "deny", "site-deny", "reject", "changed", "revoked", "foreign-acquisition",
      "permit",
    ] {
    let selection = match scenario {
      "foreign-acquisition" => {
        guard http else { continue }
        // Keep the same approved read, Site and view. Only the manifest
        // binding of this acquisition changes under the original answer.
        let replaced = {
          ..installation,
          manifest_cid: "sha256:" + "c".repeat(64),
        }
        let changed = rows
          .row_acquisition_original(0, (0, 0, 0), tuple, replaced)
          .unwrap()
        assert_not_eq(
          changed.physical_binding_cid,
          original.physical_binding_cid,
        )
        { rows, held_plan: None, bindings: Some(replaced), }
      }
      "allow" => { rows, held_plan: None, bindings: None, }
      "site-deny" => {
        guard site is Some(authority) else { continue }
        let refused = {
          ..authority,
          account: Some(
            @authorization.admit_account_configuration_json(
              @utf8.decode(withdrawn),
            ).unwrap(),
          ),
        }
        {
          held_plan: None,
          rows: row_source_policy_inputs(
            prepared,
            declaration,
            Some(refused),
            calls,
            whole,
          ),
          bindings: Some(installation),
        }
      }
      _ => plan
    }
    session.operator_settings = Some(
      (settings, "environment.json", "evidence.json"),
    )
    current.val = match scenario {
      "allow" => changed
      "deny" => withdrawn
      _ => @utf8.encode(wire)
    }
    let port : NativeLocalSourceHostAnswer = offered => {
      let subject = offered.subject()
      guard subject.tuple == tuple &&
        subject.boundary is Acquisition &&
        subject.subject_cid ==
        (if scenario == "foreign-acquisition" {
          @host.client_source_acquisition_subject_cid({
            ..original,
            physical_binding_cid: "sha256:" + "c".repeat(64),
          }).unwrap()
        } else {
          subject_cid
        }) &&
        subject.context_cid == @host.client_request_scope_cid(request) &&
        offered.answering_authorities() == ["host-policy"] else {
        abort("Source offer lost its physical read, selection or Request")
      }
      answers.val += 1
      if scenario == "changed" {
        current.val = changed
      } else if scenario == "revoked" {
        session.operator_settings = Some(
          (revoked, "environment.json", "evidence.json"),
        )
      }
      let binding : @authorization.AnswerBinding = {
        subject: { ..subject, subject_cid, },
        authority: "host-policy",
      }
      if scenario == "reject" {
        Reject(binding)
      } else {
        Permit(binding, [])
      }
    }
    let before = answers.val
    let (write, result) = capture
      .with_original_read_async(_ => {
        let write = capture
          .admit_configured_https_write_in_original_read(
            "operator",
            () => Some(current.val),
            "selected-realization",
            source_answer=Some(port),
          )
          .unwrap()
        (
          write,
          capture.authorize_source_plan(
            write.source_decision().unwrap(),
            prepared,
            request,
            definition,
            selection,
          ),
        )
      })
      .unwrap()
    if scenario == "allow" || scenario == "deny" || scenario == "site-deny" {
      assert_eq(answers.val, before)
    } else {
      assert_eq(answers.val, before + 1)
    }
    assert_eq(calls.val, 0)
    assert_eq(sends.val, 0)
    assert_eq(publications.val, 0)
    if scenario == "allow" {
      assert_true(result is Ok(None))
      continue
    }
    if scenario != "permit" {
      guard result is Err(SourceDecisionRefused((code, _))) else {
        fail("A rejected or stale answer must stop before dispatch")
      }
      assert_eq(code, @authorization.ACCOUNT_DENIED_CODE)
      continue
    }
    guard result is Ok(Some(decision)) else {
      fail("The current answer did not admit the physical Source")
    }
    assert_true(decision.matches_acquisition(0, original))
    let saved = decision.mutation_for(request, definition).unwrap()
    let restored = @host.read_client_source_delegation_original(
        request,
        definition,
        (table, key, _) => {
          guard table == saved.target.namespace_name && key == saved.target.key else {
            return Err("foreign lookup")
          }
          Ok(Some({ key, revision: 0L, body: saved.body, }))
        },
        (_, _, _) => true,
        "invalid saved Source",
      )
      .unwrap()
      .unwrap()
    assert_eq(restored.row.body, saved.body)
    assert_eq(answers.val, before + 1)
    let dispatch = (actions : Ref[Int32]) => {
      capture
      .with_original_read(_ => {
        write.authority
        .with_configured_source_checks(
          capture,
          ImmediateSourceReadGrant(request, decision),
          check => rows.authorize("operator", "actql-remote-host", check),
        )
        .map(_ => actions.val += 1)
      })
      .unwrap()
    }
    current.val = changed
    assert_true(dispatch(sends) is Err(DelegationUnavailable))
    assert_eq(sends.val, 0)
    current.val = @utf8.encode(wire)
    assert_true(dispatch(sends) is Ok(_))
    assert_eq(sends.val, 1)
    current.val = changed
    assert_true(dispatch(publications) is Err(DelegationUnavailable))
    assert_eq(publications.val, 0)
    current.val = @utf8.encode(wire)
    assert_true(dispatch(publications) is Ok(_))
    assert_eq(publications.val, 1)
    capture
    .with_original_read(host => {
      host.session.operator_settings = Some(
        (revoked, "environment.json", "evidence.json"),
      )
    })
    .unwrap()
    assert_true(dispatch(sends) is Err(DelegationUnavailable))
    assert_true(dispatch(publications) is Err(DelegationUnavailable))
    assert_eq(sends.val, 1)
    assert_eq(publications.val, 1)
    assert_eq(answers.val, before + 1)
    assert_eq(calls.val, 0)
  }
}

///|
#cfg(target="js")
async test "File delegates its checked physical read and rechecks the current Account and authority" {
  check_row_source_decisions(http=false)
}

///|
#cfg(target="js")
async test "HTTP delegates its checked Site read and rechecks the current Account and authority" {
  check_row_source_decisions(http=true)
}

///|
#cfg(target="js")
async test "Whole File and Site acquisitions keep the same physical decision boundary" {
  check_row_source_decisions(http=false, whole=true)
  check_row_source_decisions(http=true, whole=true)
}

///|
#cfg(target="js")
test "File and Site reject unknown answering targets and unaffordable installation metadata" {
  for http in [false, true] {
    let (_, config, _) = row_source_policy_fixture(http)
    let absent = row_source_policy_settings(
      "connector://missing/main/r#v", "host-policy",
    )
    let rejected = try {
      absent.admit_source_originals("config.json", _ => config) |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
      error => raise error
    }
    assert_eq(rejected, "InvalidLocalSourceAcquisitionAnsweringAuthority")
    let unfunded = try {
      absent.admit_source_originals("config.json", _ => config, funding=(_, _) => {
        false
      })
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
      error => raise error
    }
    assert_eq(unfunded, "LocalCommandPreparationLayoutUnavailable")
  }
}

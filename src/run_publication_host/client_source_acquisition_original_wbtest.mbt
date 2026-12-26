///|
test "Source admission counts legacy JSON escapes and the submitted intent at 65536 bytes" {
  let prepared = "{\"kind\":\"prepared\",\"text\":\"é\"}"
  let authorization = "{\"kind\":\"authorization\"}"
  let intent = "sha256:" + "a".repeat(64)
  fn request(payload : String) -> String {
    let inventory : Json = { "target": Json::string(payload) }
    inventory.stringify()
  }
  fn admission(inventory : String) -> Bytes {
    let document : Json = {
      "prepared": Json::string(prepared),
      "authorization": Json::string(authorization),
      "sourceInventory": Json::string(inventory),
      "submittedIntentCid": Json::string(intent),
    }
    @utf8.encode(document.stringify())
  }
  let target = "a\\b\"é😃\n"
  let padding = 65536 - admission(request(target)).length()
  let exact = request(target + "x".repeat(padding))
  let over = request(target + "x".repeat(padding + 1))
  assert_eq(admission(exact).length(), 65536)
  assert_eq(admission(over).length(), 65537)
  assert_true(
    client_source_admission_evidence_fits(
      prepared, authorization, exact, intent,
    ),
  )
  assert_false(
    client_source_admission_evidence_fits(prepared, authorization, over, intent),
  )
}

///|
test "Source admits exact delegated read evidence and observes it without acquisition" {
  verify_delegated_source_original(resident_source_program, 1)
}

///|
test "Source delegation retains three checked occurrences within the journal byte limit" {
  verify_delegated_source_original(pure_three_source_document, 3)
}

///|
fn verify_delegated_source_original(
  document : String,
  count : Int32,
) -> Unit raise {
  let prepared = multi_source_prepared(document)
  let request = prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "delegated-source",
  ).unwrap()
  let limits = run_materials_limits()
  let compiled = issue_client_task_compiled_run(
    prepared,
    issue_prepared_client_task_compilation(
      prepared,
      run_materials_manifests(),
      limits.sequence,
      limits.max_sequence_steps,
      limits.max_sequence_work,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
    ).unwrap(),
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "resident-source-scope", "delegated-source", "2026-10-03T00:00:00.000Z",
    "2026-10-04T00:00:00.000Z",
  ).unwrap()
  let occurrences = select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(occurrences), count)
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"allow-right","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["connector://crm/right/r#v"]},"operation":{"any_of":["read"]},"exclusions":[]},{"entry_id":"delegate-left","outcome":"delegate","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["connector://crm/main/r#v"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let members = FixedArray::makei(count, index => {
    let subject = client_direct_acquisition_occurrence_subject(
      occurrences, index,
    ).unwrap()
    let facts = @planning.selected_source_evidence_facts(subject.source).unwrap()
    let (stage, input, _) = client_direct_acquisition_occurrence_at(
      occurrences, index,
    ).unwrap()
    let tuple : @authorization.AccessTuple = {
      principal: "operator",
      connection: "cli",
      resource: facts.source_ref,
      operation: "read",
    }
    let original : ClientSourceAcquisitionOriginal = {
      coordinates: [stage, input, index],
      source_ref: facts.source_ref,
      source_contract_cid: facts.source_contract_cid,
      carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
      source_data_policy_cid: facts.source_data_policy_cid,
      data_classification: facts.data_classification,
      source_view_contract_cid: facts.source_view_contract_cid,
      whole_input: false,
      selection_cids: [
        "sha256:" + "c".repeat(64),
        "sha256:" + "d".repeat(64),
        "sha256:" + "e".repeat(64),
      ],
      read_tuple_cid: client_source_acquisition_read_tuple_cid(tuple).unwrap(),
      physical_binding_cid: "sha256:" + "1".repeat(64),
      connector_id: if facts.source_ref == "connector://crm/main/r#v" {
        "crm/main"
      } else {
        "crm/right"
      },
      connector_registration: "fixture",
      connector_revision: "fixture",
      binding_cid: "sha256:" + "2".repeat(64),
    }
    (original, tuple)
  })
  let inventory : ClientSourceAcquisitionOriginals = {
    environment_cid: prepared_client_check_environment_cid(prepared),
    acquisitions: members.map(selection => selection.0),
  }
  // Two independent acquisitions of the left Source each own an exact
  // decision. Enough real claims exercise decoding past the old fixed size.
  let required_claims = Array::makei(if count == 3 { 24 } else { 1 }, index => {
    "source-reviewed-" + index.to_string()
  })
  let decisions = members.map(selection => {
    let (original, tuple) = selection
    guard @authorization.evaluate_account(account, tuple) is Delegate(delegated) else {
      return None
    }
    let subject_cid = client_source_acquisition_subject_cid(original).unwrap()
    let context_cid = client_request_scope_cid(request)
    let bound = @authorization.prepare_decision_request(
      delegated,
      configuration_cid=account.configuration_cid(),
      boundary=Acquisition,
      subject_cid~,
      context_cid~,
      answering_authorities=["host-policy"],
      required_claims~,
    ).unwrap()
    let permit = @authorization.admit_host_answer(
      bound,
      Permit(
        { subject: bound.subject(), authority: "host-policy", },
        required_claims,
      ),
    ).unwrap()
    Some(
      @authorization.bind_dispatch_authorization(
        account,
        tuple,
        Acquisition,
        subject_cid,
        context_cid,
        delegated_action=Some(permit),
      ).unwrap(),
    )
  })
  assert_eq(
    decisions.iter().filter_map(decision => decision).count(),
    if count == 3 {
      2
    } else {
      1
    },
  )
  let tuples = members.iter().map(selection => selection.1).collect()
  let make = (originals, permits) => {
    prepare_client_source_delegation_original(
      prepared,
      request,
      definition,
      originals,
      permits,
      "operator",
      tuples,
      (_, _, _) => Ok(()),
    )
  }
  let accepted = make(inventory, decisions).unwrap()
  let exact = accepted.mutation_for(request, definition).unwrap()
  assert_true(accepted.current_account(account))
  let changed_account = @authorization.admit_account_configuration_json(
    wire.replace(old="\"delegate\"", new="\"deny\""),
  ).unwrap()
  assert_false(accepted.current_account(changed_account))
  let selected = tuples[0]
  let authorities = reference => {
    if reference == inventory.acquisitions[0].source_ref {
      Some(["host-policy"])
    } else {
      None
    }
  }
  assert_true(
    accepted.permits_current_read(request, account, selected, authorities),
  )
  assert_false(
    accepted.permits_current_read(request, account, selected, _ => None),
  )
  assert_false(
    accepted.permits_current_read(
      request, changed_account, selected, authorities,
    ),
  )
  for
    other in [
      { ..selected, connection: "other", },
      { ..selected, principal: "other", },
      { ..selected, resource: "other", },
      { ..selected, operation: "write", },
    ] {
    tuples[0] = other
    assert_true(make(inventory, decisions) is Err(Encoding))
    assert_false(
      accepted.permits_current_read(request, account, other, authorities),
    )
  }
  tuples[0] = selected
  assert_true(make(inventory, FixedArray::make(count, None)) is Err(Encoding))
  let original = inventory.acquisitions[0]
  let changed = {
    ..original,
    physical_binding_cid: "sha256:" + "3".repeat(64),
  }
  let changed_sources = FixedArray::makei(count, index => {
    if index == 0 {
      changed
    } else {
      inventory.acquisitions[index]
    }
  })
  assert_true(
    make({ ..inventory, acquisitions: changed_sources, }, decisions)
    is Err(Encoding),
  )
  let reads = Ref(0)
  let observe = (body, revision, fund) => {
    read_client_source_delegation_original(
      request,
      definition,
      (table, key, _) => {
        reads.val += 1
        guard table == exact.target.namespace_name && key == exact.target.key else {
          return Err("foreign journal lookup")
        }
        Ok(Some({ key, revision, body, }))
      },
      fund,
      "source custody refused",
    )
  }
  if count == 1 {
    let legacy = encode_client_source_acquisition_originals(
      request,
      definition,
      inventory,
      (_, _, _) => Ok(()),
    ).unwrap()
    assert_true(observe(legacy, 0L, (_, _, _) => true) is Ok(None))
    let body = parse_plan_identity_value(
      @utf8.decode(legacy),
      CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES,
      128,
      5,
    ).unwrap()
    guard @canonical.object_field(body, "authority_scope_cid")
      is Some(@canonical.String(scope)) &&
      @canonical.object_field(body, "run_definition_cid")
      is Some(@canonical.String(run)) &&
      @canonical.object_field(body, "acquisitions")
      is Some(@canonical.Array(acquisitions)) &&
      @canonical.array_values(acquisitions) is [one] &&
      @canonical.object_field(one, "source_ref")
      is Some(@canonical.String(source)) else {
      fail("Source admission retains the Run and its single exact Source")
    }
    assert_eq(scope, client_request_authority_scope_cid(request))
    assert_eq(run, @publication.publication_contract_identity(definition))
    assert_eq(source, "connector://crm/main/r#v")
    let point = client_source_acquisition_original_point(request, definition)
    assert_eq(point.key, client_request_scope_cid(request) + ":" + run)
    guard @canonical.object_field(one, "installation_binding") is Some(binding) &&
      @canonical.object_field(binding, "connector_registration")
      is Some(@canonical.String(registration)) &&
      @canonical.object_field(binding, "binding_cid")
      is Some(@canonical.String(binding_cid)) &&
      @canonical.object_field(one, "read_tuple_cid")
      is Some(@canonical.String(read_tuple_cid)) &&
      @canonical.object_field(one, "physical_binding_cid")
      is Some(@canonical.String(physical_binding_cid)) else {
      fail(
        "Source admission records the installation and exact physical identities",
      )
    }
    assert_eq(registration, original.connector_registration)
    assert_eq(binding_cid, original.binding_cid)
    assert_eq(read_tuple_cid, original.read_tuple_cid)
    assert_eq(physical_binding_cid, original.physical_binding_cid)
    assert_true(@canonical.object_field(one, "connection") is None)
    assert_true(@canonical.object_field(one, "instance_origin") is None)
    assert_true(@canonical.object_field(binding, "connection") is None)
    assert_true(@canonical.object_field(binding, "instance_origin") is None)
  }
  let measured_nodes = Ref(0)
  let restored = observe(exact.body, 0L, (_, nodes, _) => {
      measured_nodes.val = nodes
      true
    })
    .unwrap()
    .unwrap()
  assert_eq(restored.namespace_name, exact.target.namespace_name)
  assert_eq(restored.row.key, exact.target.key)
  assert_eq(restored.row.revision, 0L)
  assert_eq(restored.row.body, exact.body)
  if count == 3 {
    assert_true(measured_nodes.val > 128)
  }
  assert_true(
    observe(exact.body, 1L, (_, _, _) => true) is Err("source custody refused"),
  )
  assert_true(
    observe(exact.body, 0L, (_, _, _) => false) is Err("source custody refused"),
  )
  let swapped = @utf8.decode(exact.body).replace_all(
    old=original.physical_binding_cid,
    new=changed.physical_binding_cid,
  )
  assert_true(
    observe(@utf8.encode(swapped), 0L, (_, _, _) => true)
    is Err("source custody refused"),
  )
  let changed_connection = @utf8.decode(exact.body).replace(
    old="\"connection\":\"cli\"",
    new="\"connection\":\"other\"",
  )
  assert_true(
    observe(@utf8.encode(changed_connection), 0L, (_, _, _) => true)
    is Err("source custody refused"),
  )
  assert_eq(reads.val, if count == 1 { 6 } else { 5 })
}

///|
fn installed_native_source_prepared(
  declarations~ : Bool = true,
) -> @publication_host.PreparedClientProgram {
  let catalog = if declarations {
    resident_native_source_evidence_catalog()
  } else {
    query_amount_nullable_catalog()
  }
  let wire = @environment.member_environment(
    @environment.source_request_member(
      @environment.source_request_at(catalog, 0).unwrap(),
    ),
  )
  let view_cid = if declarations {
    "sha256:1f5ce9a50072a24f9cf0673d174f4f0639a216cc5537277e15299fef59db921f"
  } else {
    "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"
  }
  let schema_cid = if declarations {
    "sha256:19f617653f557bcc5e2d851a889101df45e60326a4192a6fe5b109ccef4d0a1e"
  } else {
    "sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4"
  }
  let environment = @program_check.checking_environment(
    wire,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  // The independent Native SourceView/schema and declared receipt Capability
  // come from the existing real Native acceptance catalog, not a Client claim.
  let publication = "{\"environmentCid\":\"" +
    @environment.cid(wire) +
    "\",\"aliases\":[{\"name\":\"records\",\"sourceRef\":\"connector://crm/main/r#v\",\"sourceViewContractCid\":\"" +
    view_cid +
    "\",\"schemaContractCid\":\"" +
    schema_cid +
    "\"}],\"tableWrites\":[]}"
  let context = @local_input.bind_local_published_input_context(
    environment,
    publication,
    None,
  ).unwrap()
  let input = @local_input.prepare_local_input_material(
    Aql(
      "WITH acquired AS (SELECT id FROM records WHERE id > 2) FROM acquired |> EXTEND id + 1 AS value |> SELECT value |> RESULT answer",
    ),
    environment,
    None,
    Some(context),
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  @local_input.local_prepared_program(input)
}

///|
fn installed_native_source_contracts() -> @client_local_host.ClientInstalledSequenceContracts raise {
  @client_local_host.prepare_installed_sequence_contracts(
    @identity.stringify_value(registered_body(), 100000, 10000, 100),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    Some(@identity.stringify_value(registered_fragment(), 100000, 10000, 100)),
    None,
  ).unwrap()
}

///|
fn installed_native_source_requirement(
  prepared : @publication_host.PreparedClientProgram,
) -> @planning.QueryRequirement raise {
  @client_local_host.prepare_local_query_requirement(
    prepared,
    0,
    0,
    installed_native_source_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    Some(@identity.stringify_value(registered_fragment(), 100000, 10000, 100)),
    None,
    registered_rows=Some({
      source_ref: "connector://crm/main/r#v",
      max_rows: query_capture_receive_fixture().max_rows,
    }),
  ).unwrap()
}

///|
fn installed_native_source_candidate(
  prepared : @publication_host.PreparedClientProgram,
) -> Result[
  @acquisition_host.NativeHostConfiguration,
  @acquisition_host.ClientDuckDBAcquisitionIssue,
] raise {
  let (query, evidence) = query_evidence_test_bodies()
  @acquisition_host.prepare_client_duckdb_acquisition(
    installed_native_source_requirement(prepared),
    "main",
    "records",
    @identity.stringify_value(query, 100000, 10000, 100),
    @identity.stringify_value(evidence, 100000, 10000, 100),
    receive=query_capture_receive_fixture(),
  )
}

///|
test "Local single Source plans its retained suffix before physical acquisition" {
  let prepared = installed_native_source_prepared()
  let selected = installed_native_source_candidate(prepared).unwrap()
  let registry = @identity.stringify_value(
    registered_body(),
    100000,
    10000,
    100,
  )
  let values = @identity.stringify_value(
    registered_values(),
    100000,
    10000,
    100,
  )
  let fragment = Some(
    @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
  )
  let installed = @client_local_host.prepare_installed_sequence_contracts(
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let capture = @acquisition_host.native_capture_configuration(selected)
  let quote = @acquisition_host.configured_capture_capacity(capture).unwrap()
  let capacity = @client_local_host.installed_pending_query_capture_capacity(
    @acquisition_host.configured_capture_requirement(capture),
    quote.retained_bytes,
    quote.execution_bytes,
  ).unwrap()
  let ledger = @client_local_host.prepare_single_captured_local_installed_ledger(
    prepared,
    capacity,
    0L,
    0L,
    installed,
    values,
    fragment,
    None,
  ).unwrap()
  let planned = @resources.ledger_limits(ledger)
  assert_true(planned.retained_bytes > 200000000L)
  assert_true(planned.retained_bytes <= 536870912L)
  assert_eq(planned.execution_bytes, 536870912L)
  // Invalid installed contracts do not produce a fabricated fitting plan.
  assert_true(
    @client_local_host.prepare_installed_sequence_contracts(
      "{}",
      values,
      fragment,
      None,
    )
    is Err(_),
  )
  assert_true(
    @client_local_host.prepare_single_captured_local_installed_ledger(
      prepared,
      capacity,
      0L,
      0L,
      installed,
      "{}",
      fragment,
      None,
    )
    is None,
  )
}

///|
test "Local Native Source does not invent missing registered receipt Capabilities" {
  assert_true(
    installed_native_source_candidate(
      installed_native_source_prepared(declarations=false),
    )
    is Err(Candidate),
  )
}

///|
test "Native Source capability identifies the independently pinned shared process-evidence contract" {
  let requirement = installed_native_source_requirement(
    installed_native_source_prepared(),
  )
  let context = @acquisition_host.prepare_native_source_evidence_context(
    requirement,
  ).unwrap()
  assert_true(
    @acquisition_host.source_evidence_context_supports(
      context, "sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3",
    ),
  )
  assert_false(
    @acquisition_host.source_evidence_context_supports(
      context, "sha256:db7ce19477afd82a8488a9f64fd75697c850eaaccdc738995483cc138a06361a",
    ),
  )
}

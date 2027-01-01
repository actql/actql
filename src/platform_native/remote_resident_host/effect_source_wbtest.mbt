///|
fn resident_effect_source_prepared() -> @host.PreparedClientEffectComputation {
  let environment = @host.admit_client_check_environment(
    resident_effect_source_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  @host.prepare_client_effect_computation(
    Unsubmitted,
    resident_effect_source_document,
    Json,
    environment,
    None,
    [],
    {
      program: @host.client_standard_program_preparation_limits(),
      max_members: 1,
      max_header_work: 1000,
      mapping: {
        max_bytes: 20000,
        max_nodes: 2000,
        max_depth: 100,
        max_members: 100,
      },
      max_mapping_work: 1000,
      effects: {
        max_members: 1,
        max_work: 1000,
        max_admission_nodes: 100,
        max_admission_depth: 10,
        max_admission_text_bytes: 1000,
      },
    },
  ).unwrap()
}

///|
fn resident_effect_source_requirement(
  source_ref~ : String = "connector://crm/main/r#v",
  contract~ : String = "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
  task~ : Int32 = 0,
  source_index~ : Int32 = 0,
  max_rows~ : Int32 = 100,
) -> Result[@planning.QueryRequirement, ResidentSourceIssue] {
  prepare_resident_effect_source_requirement(
    resident_effect_source_prepared(),
    task,
    source_index,
    resident_effect_installed_contracts(),
    resident_effect_source_values,
    Some(resident_effect_source_fragment),
    source_ref,
    contract,
    max_rows~,
  )
}

///|
test "Effect Source preparation retains the existing two-task checked owner" {
  let prepared = resident_effect_source_prepared()
  let effects = @host.prepared_client_effect_computation_graph(prepared)
  assert_eq(
    @strategy.graph_task_count(
      @strategy.checked_effect_computation_graph(effects),
    ),
    2,
  )
  assert_eq(effects.graph_value().effect_members().length(), 1)
  let requirement = resident_effect_source_requirement().unwrap()
  let facts = @planning.query_requirement_source_evidence_facts(requirement).unwrap()
  let values = @planning.query_source_evidence_fact_values(facts)
  assert_eq(values[0], "connector://crm/main/r#v")
  assert_eq(
    values[1],
    "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
  )
}

///|
test "Effect Source refuses a different logical Site Source before physical selection" {
  assert_true(
    resident_effect_source_requirement(source_ref="connector://crm/other/r#v")
    is Err(ForeignInput),
  )
}

///|
test "Effect Source refuses a different trusted contract before physical selection" {
  assert_true(
    resident_effect_source_requirement(contract="sha256:" + "0".repeat(64))
    is Err(ForeignInput),
  )
}

///|
test "Effect Source refuses a dependency task as an acquisition root" {
  assert_true(resident_effect_source_requirement(task=1) is Err(Query(_)))
}

///|
test "Effect Source refuses a nonexistent source occurrence" {
  assert_true(
    resident_effect_source_requirement(source_index=1) is Err(Query(_)),
  )
}

///|
test "Effect Source rejects an invalid execution registry without a physical fallback" {
  assert_true(
    @local.prepare_installed_sequence_contracts(
      "{}",
      resident_effect_source_values,
      Some(resident_effect_source_fragment),
      None,
    )
    is Err(@local.Unsupported),
  )
}

///|
fn resident_effect_installed_contracts() -> @local.ClientInstalledSequenceContracts {
  @local.prepare_installed_sequence_contracts(
    resident_effect_source_registry,
    resident_effect_source_values,
    Some(resident_effect_source_fragment),
    None,
  ).unwrap()
}

///|
test "Effect acquisition uses the installed Query receiver with the existing capture allowance" {
  let receive = ResidentQueryReceiveLimits::from_source(
    100,
    { max_rows: 100, max_cells: 1000, max_nodes: 1000, max_text_bytes: 10000, },
    {
      max_rows: 100,
      max_bytes: 100000,
      max_nodes: 10000,
      max_text_bytes: 100000,
    },
    {
      max_nodes: 10000,
      max_text_bytes: 10000,
      max_depth: 100,
      max_work: 100000,
    },
  )
  let requirement = resident_effect_source_requirement(
    max_rows=receive.max_rows,
  ).unwrap()
  let limits = resident_effect_query_acquisition_limits(receive, requirement)
  let capacity = @duckdb_host.prepared_native_capacity(limits).unwrap()
  // Charge the complete receiver, leaving the current Site engine allowance.
  assert_true(capacity.retained_bytes < 16777216L)
  assert_true(capacity.execution_bytes + 67108864L < 134217728L)
  assert_eq(limits.completion.records.max_bytes, 65536)
  assert_eq(limits.completion.capture.max_bytes, 65536)
  assert_eq(limits.physical.max_cells, receive.physical.max_cells)
  assert_eq(limits.transport.max_rows, receive.transport.max_rows)
  assert_eq(limits.output_rows, receive.max_rows)
  assert_eq(limits.retention.max_text_bytes, receive.retention.max_text_bytes)
}

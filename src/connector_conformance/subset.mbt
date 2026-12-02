///|
/// Conformance configuration only. Execution, settlement and publication are
/// entirely in the installed modules and the standard Host, on every target.
/// 0 = Local only, 1 = independent numeric only, 2 = both.
pub fn configure_subset(
  run : @strategy.CapturedDAG,
  sequences : Array[@execution.GeneratedSequence],
  mode : Int32,
  managed_providers~ : Array[@local.ManagedProvider] = [],
  retained_output~ : Bool = false,
  execution_work~ : Int32 = 100000,
  operation_entries~ : Int32 = 10000,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] {
  if mode < 0 || mode > 2 {
    abort("invalid conformance configuration")
  }
  if @strategy.captured_compute_first_task(run) == 0 && mode != 0 {
    abort("source-free conformance requires the Local-only subset")
  }
  let count = if mode == 2 { 2 } else { 1 }
  let registry = @connector.prepare_capability_registry(
    Array::makei(count, i => {
      name: if i == 0 {
        "first-installed"
      } else {
        "second-installed"
      },
      acquisition: false,
      fixed_compute: true,
      effect: false,
    }),
    count,
    100,
  ).unwrap()
  let driver = @host.open_dispatch_driver(run)
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  let modules = @builtin.configure_compute_modules(
    driver,
    registry,
    count,
    _ => @strategy.RunIssue::ForeignCandidate,
    with_local=if mode != 1 {
      Some(
        (
          @connector.capability_registration_at(registry, 0).unwrap(),
          {
            sequences,
            managed_providers,
            managed_capacity: {
              contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
              max_rows: 100,
              max_value_bytes: 10000,
              common_fragment: None,
            },
            execution: {
              rows: {
                max_rows: 100,
                metadata_entries: 10000,
                retained_entries: 10000,
                operation_entries,
                input_values: values,
                output_values: values,
              },
              max_work: execution_work,
              max_frames: 100,
            },
            measurement,
            max_work: 100,
          },
          issue => {
            match issue {
              @local_driver.Configuration(value) =>
                @strategy.RunIssue::Compute(value)
              @local_driver.Execution(value) => value
              @local_driver.Preparation(Materializing(Candidate(value))) =>
                @strategy.RunIssue::Compute(value)
              _ => @strategy.RunIssue::ForeignCandidate
            }
          },
          _ => @strategy.RunIssue::ForeignCandidate,
        ),
      )
    } else {
      None
    },
    with_reference_compute=if mode != 0 {
      Some(
        (
          @connector.capability_registration_at(registry, count - 1).unwrap(),
          {
            sequences: sequences.map(
              @execution.generated_completion_preparation,
            ),
            limits: {
              max_work: 100,
              max_entries: 100,
              max_name_bytes: 10000,
              values,
              physical: measurement,
              roots: measurement,
            },
            expressions: {
              max_nodes: 1000,
              max_work: 10000,
              max_depth: 100,
              max_literal_nodes: 1000,
              max_literal_text_bytes: 10000,
            },
            milliseconds: Some(1L),
            max_work: 100,
          },
          issue => issue,
          issue => issue,
        ),
      )
    } else {
      None
    },
  ).unwrap()
  if mode != 1 {
    @local_driver.configure_local_retained_inputs(
      @builtin.configured_local_module(modules).unwrap(),
      {
        max_rows: 100,
        values,
        wire: {
          max_columns: 100,
          max_order_work: 10000,
          max_bytes: 10000,
          max_nodes: 10000,
          max_depth: 64,
        },
        row: {
          max_bytes: 10000,
          max_nodes: 10000,
          max_depth: 64,
          max_text_bytes: 10000,
        },
        max_batch_bytes: 10000,
      },
      Some(1L),
    ).unwrap()
    // A retained Store output selects the Local retained-output driver.
    if retained_output {
      @local_driver.configure_local_retained_output(
        @builtin.configured_local_module(modules).unwrap(),
        {
          max_rows: 100,
          values,
          wire: {
            max_columns: 100,
            max_order_work: 10000,
            max_bytes: 10000,
            max_nodes: 10000,
            max_depth: 64,
          },
          max_batch_bytes: 10000,
        },
        Some(1L),
      ).unwrap()
    }
    let schedule = @cost.prepare_rate_schedule(
      @builtin.local_estimate_work_slots(),
      [
        {
          work_slots: [0, 1, 2, 3, 4],
          fixed_ms: Some(10L),
          per_row_ms: Some(0L),
          per_wire_byte_ms: Some(0L),
          per_pair_ms: Some(0L),
        },
      ],
      100,
    ).unwrap()
    let policy = @builtin.prepare_local_estimate_policy(modules, {
      schedules: Array::make(sequences.length(), schedule),
      eligible: [],
      max_work: 1000,
    }).unwrap()
    @builtin.install_configured_estimate_policy(policy).unwrap()
  }
  let installed = @builtin.open_configured_compute_host(
    modules,
    registry,
    {
      contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
      max_rows: 100,
      max_value_bytes: 10000,
      common_fragment: None,
    },
    100,
    10000,
    count,
  ).unwrap()
  // Adaptive input statistics describe a captured acquisition root. A
  // source-free root uses the installed Compute estimates, as in the
  // ordinary source-free Local Host, without inventing an acquisition.
  if @strategy.captured_compute_first_task(run) == 1 {
    @host.configure_compute_host_estimates(
      @builtin.configured_host_runtime(installed),
      Array::make(sequences.length(), Some(1000)),
      {
        max_offers: sequences.length() * count,
        max_strategies: 8,
        max_work: 10000,
        max_revisions: sequences.length(),
      },
      0,
    ).unwrap()
  } else {
    // Retained output uses materializing tickets, including the zero-input
    // root. Resolve their real installed offers through common selection;
    // managed input selection may subsequently refine the same revision.
    let installed_local = @builtin.configured_local_module(modules).unwrap()
    let offers = Array::makei(sequences.length(), task => {
      @local_driver.estimate_local_dispatch_offer(
        installed_local,
        task,
        [{ work_slots: [0, 1, 2, 3, 4], milliseconds: Some(10L), }],
        1000,
      ).unwrap()
    })
    @strategy.configure_strategy_search(run, {
      max_offers: sequences.length(),
      max_strategies: 8,
      max_work: 10000,
      max_revisions: sequences.length(),
    }).unwrap()
    let choices = @strategy.prepare_strategy_choices(
      run,
      offers,
      registry,
      None,
    ).unwrap()
    @strategy.commit_strategy_choice(choices, None).unwrap() |> ignore
  }
  installed
}

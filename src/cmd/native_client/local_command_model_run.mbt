///|
// Keep the exact original Scope inventory on the existing command until the
// Request and its Model reads acknowledge retirement.
priv struct LocalCommandModelRun {
  compiled : @run_host.ClientCompiledRun
  definition : @publication.PublicationContract
  graphs : Array[@run_host.ClientInferPlanGraph]
  requirements : @local_values.ClientLocalRequirements?
  scopes : Array[@run_host.ClientModelReadScope]
  reads : Array[@run_host.ClientModelReadPreparation?]
  completions : Array[@infer.OutputUse?]
  mut whole_inputs : LocalCommandWholeModelInputs?
  approval : LocalCommandInstalledModelApproval?
  mut resumed : @local_host.NativeClaimedModelResume?
  mut submitted : @local_host.NativeClientSubmittedIntentRecord?
}

///|
// At most one task is prepared before its managed provider opens. Earlier
// workers retain their own already bound Scope, alongside the File producer.
priv struct LocalCommandWholeModelInputs {
  sources : Array[@run_host.ClientInferComposedSources]
  mut pending : (Int32, @local_host.NativeWholeModelResultInputs)?
}

///|
priv enum LocalCommandModelModule {
  SourceFreeModelModule(
    @local_values.ClientInstalledManagedSourceFreePreparation,
  )
  FileModelModule(@local_values.ClientInstalledManagedCapturePlan)
}

///|
fn LocalCommandModelRun::finish_scopes(
  self : Self,
) -> Result[Bool, @run_host.ClientModelReadPreparationIssue] {
  @run_host.finish_client_model_work_reads(
    self.compiled,
    self.definition,
    self.graphs,
    self.scopes,
    self.reads,
    true,
  )
}

///|
fn[T] LocalCommandPreparationOriginal::require_model_plan(
  self : Self,
  result : Result[T, @local_values.ClientInstalledManagedRunIssue],
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessModelPlan(issue))
      stop("LocalOriginalModelPlanUnavailable")
    }
  }
}

///|
// Both module forms register the original ordered Model providers through
// the same retained command. Source locators are selected only for File.
fn LocalCommandBusinessPreparation::prepare_model_module(
  self : Self,
  business : LocalCommandBusinessOriginal,
  parent : @local_values.ClientRequestPreparation[LocalCommandBusinessInput],
  input : LocalCommandBusinessInput,
  model : LocalCommandModelCompilation,
  request : @run_host.ClientRequestIdentity,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> LocalCommandModelModule raise ClientStop {
  let count = model.graphs.length()
  let component_factory = if count == 1 {
    Some((_, prefix, suffix) => {
      self.original.configured_native_model_provider(
        business, model, 0, prefix, suffix,
      )
    })
  } else {
    None
  }
  let components_factory = if count > 1 {
    Some((index, _, prefix, suffix) => {
      self.original.configured_native_model_provider(
        business, model, index, prefix, suffix,
      )
    })
  } else {
    None
  }
  let providers = if count == 1 { 1 } else { 0 }
  match self.file_source {
    Some(Original(sources)) => {
      let (selected, sources) = prepare_local_native_model_file_request_module(
        self.original,
        parent,
        input,
        model.program,
        request,
        compiled,
        definition,
        model.compilation,
        sources,
        self.installed_contracts,
        providers,
        component_factory,
        components_factory,
      )
      self.file_source = Some(sources)
      FileModelModule(selected)
    }
    None => {
      let prepared = Ok(
        @local_values.prepare_request_model_source_free_module(
          parent,
          input,
          request,
          compiled,
          definition,
          model.compilation,
          self.installed_contracts,
          true,
          providers,
          native_request_provider_factory,
          component_factory~,
          components_factory~,
        ),
      ) catch {
        issue => Err(CommandBusinessModelGraph(issue))
      }
      let selected = local_command_query_preparation_result(
        self.original,
        prepared,
        "LocalOriginalModelModuleUnavailable",
      )
      SourceFreeModelModule(selected)
    }
    _ => stop("LocalBusinessOriginalUnavailable")
  }
}

///|
fn LocalCommandBusinessPreparation::prepare_model_run(
  self : Self,
  model : LocalCommandModelCompilation,
  request : @run_host.ClientRequestIdentity,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  approval~ : LocalCommandInstalledModelApproval? = None,
) -> @run_host.ClientLocalNodeInferFirstWriteMaterials raise ClientStop {
  guard self.original.business is Some(business) &&
    self.original.host is Some(host) &&
    business.execution is Some(execution) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_body is Some(body) &&
    business.request_run is None &&
    business.model_run is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  self.original.with_business_request(self.capture, () => {
    let count = model.graphs.length()
    let selected = self.prepare_model_module(
      business, parent, input, model, request, compiled, definition,
    )
    let requirements = match selected {
      SourceFreeModelModule(original) =>
        Some(
          original
          .model_local_requirements(model.program)
          .unwrap_or_else(() => {
            stop("LocalOriginalModelPublicationLimitsUnavailable")
          }),
        )
      FileModelModule(_) => None
    }
    let plan = if count == 1 {
      let limits = model.bounds[0]
      self.original.require_model_plan(
        match selected {
          SourceFreeModelModule(original) =>
            @local_values.prepare_request_model_source_free_plan(
              parent,
              input,
              original,
              request,
              compiled,
              definition,
              model.occurrences[0],
              model.graphs[0],
              limits.model.ledger,
              limits.mapping.logical.max_live_value_bytes,
              limits.identity.wire.max_bytes.to_int64(),
              limits.input.rows.operation_entries,
              limits.input.rows.retained_entries,
              limits.input.rows.metadata_entries,
            )
          FileModelModule(original) =>
            @local_values.prepare_request_model_capture_plan(
              parent,
              input,
              original,
              request,
              compiled,
              definition,
              model.occurrences[0],
              model.graphs[0],
              limits.model.ledger,
              limits.mapping.logical.max_live_value_bytes,
              limits.identity.wire.max_bytes.to_int64(),
              limits.input.rows.operation_entries,
              limits.input.rows.retained_entries,
              limits.input.rows.metadata_entries,
            )
        },
      )
    } else {
      self.prepare_model_group_plan(
        model, parent, input, selected, request, compiled, definition,
      )
    }
    let quantities = native_model_plan_quantities(model.graphs)
    let scopes = if count == 1 {
      [
        self.original.require_model_plan(
          @local_values.prepare_request_model_read_scope(
            parent,
            input,
            plan,
            quantity_limits=Some(quantities),
          ),
        ),
      ]
    } else {
      self.original.require_model_plan(
        @local_values.prepare_request_models_read_scopes(
          parent,
          input,
          plan,
          quantity_limits=Some(quantities),
        ),
      )
    }
    // Publish the Scope to cleanup before returning the input or switching
    // from Request preparation to the managed Run.
    business.model_run = Some({
      compiled,
      definition,
      graphs: model.graphs,
      requirements,
      scopes,
      reads: Array::make(count, None),
      completions: Array::make(count, None),
      whole_inputs: None,
      approval,
      resumed: None,
      submitted: None,
    })
    business.model_work = Array(capacity=count)
    let material = @local_values.issue_request_model_run_materials(
      parent, input, request, compiled, definition,
    ) catch {
      issue => {
        self.original.retain_primary(CommandBusinessModelGraph(issue))
        stop("LocalOriginalModelPreparationUnavailable")
      }
    }
    match
      @local_values.complete_request_model_preparation(parent, input, plan) {
      Err(issue) => {
        self.original.retain_primary(CommandRequestPreparation(issue))
        stop("LocalOriginalModelPreparationUnavailable")
      }
      Ok(_) => ()
    }
    match @local_host.return_native_client_submitted_request_body(body) {
      Err(_) => stop("LocalRequestBodyReturnPending")
      Ok(_) => business.request_body = None
    }
    let run = self.original.require_model_plan(
      @local_values.begin_request_model_managed_run(
        parent,
        request,
        scopes[0],
        scopes=if count == 1 { None } else { Some(scopes) },
      ),
    )
    business.request_run = Some(run)
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
    @local_values.prepare_installed_node_infer_journal_materials(
      run,
      model.program,
      request,
      material,
      () => {
        business.active &&
        !self.original.closing &&
        !self.original.closed &&
        self.original.primary is None &&
        host.require_domain_retained_execution_current(execution) is Ok(_)
      },
    ).unwrap_or_else(() => stop("LocalOriginalModelPreparationUnavailable"))
  })
}

///|
fn LocalCommandBusinessPreparation::prepare_model_group_plan(
  self : Self,
  model : LocalCommandModelCompilation,
  parent : @local_values.ClientRequestPreparation[LocalCommandBusinessInput],
  input : LocalCommandBusinessInput,
  selected : LocalCommandModelModule,
  request : @run_host.ClientRequestIdentity,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> @local_values.ClientInstalledManagedModelPlan raise ClientStop {
  let count = model.graphs.length()
  self.original.require_model_plan(
    @local_values.reserve_request_models_plan_projection(parent, input, count),
  )
  let ledger = Array(capacity=count)
  let retained = Array(capacity=count)
  let execution = Array(capacity=count)
  let mut reservations = 0L
  let mut holdings = 0L
  let mut delegations = 0L
  for limits in model.bounds {
    ledger.push(limits.model.ledger)
    retained.push(limits.mapping.logical.max_live_value_bytes)
    execution.push(limits.identity.wire.max_bytes.to_int64())
    reservations += limits.input.rows.operation_entries.to_int64()
    holdings += limits.input.rows.retained_entries.to_int64()
    delegations += limits.input.rows.metadata_entries.to_int64()
  }
  if reservations > 2147483647L ||
    holdings > 2147483647L ||
    delegations > 2147483647L {
    stop("LocalOriginalModelBoundsUnavailable")
  }
  self.original.require_model_plan(
    match selected {
      SourceFreeModelModule(original) =>
        @local_values.prepare_request_models_source_free_plan(
          parent,
          input,
          original,
          request,
          compiled,
          definition,
          model.occurrences,
          model.graphs,
          ledger,
          retained,
          execution,
          reservations.to_int(),
          holdings.to_int(),
          delegations.to_int(),
        )
      FileModelModule(original) =>
        @local_values.prepare_request_models_capture_plan(
          parent,
          input,
          original,
          request,
          compiled,
          definition,
          model.occurrences,
          model.graphs,
          ledger,
          retained,
          execution,
          reservations.to_int(),
          holdings.to_int(),
          delegations.to_int(),
        )
    },
  )
}

///|
// The transport policy derives these same totals from each exact contract.
// Common still applies each member's separate attempt and cumulative guards.
fn native_model_plan_quantities(
  graphs : Array[@run_host.ClientInferPlanGraph],
) -> @initial_resources.QuantityAmounts raise ClientStop {
  @local_host.native_model_plan_quantities(graphs).unwrap_or_else(() => {
    stop("LocalOriginalModelBoundsUnavailable")
  })
}

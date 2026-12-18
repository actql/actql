///|
// Keep the exact original Scope inventory on the existing command until the
// Request and its Model reads acknowledge retirement.
priv struct LocalCommandModelRun {
  owner : @local_host.NativeLocalModelReadOwnership
  requirements : @local_values.ClientLocalRequirements?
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
) -> @local_host.NativeLocalModelModule raise ClientStop {
  let count = model.plan.graphs.length()
  let component_factory = if count == 1 {
    Some((_, prefix, suffix) => {
      self.original.configured_native_model_provider(
        business,
        model.plan.graphs[0],
        model.plan.bounds[0],
        0,
        prefix,
        suffix,
      )
    })
  } else {
    None
  }
  let components_factory = if count > 1 {
    Some((index, _, prefix, suffix) => {
      self.original.configured_native_model_provider(
        business,
        model.plan.graphs[index],
        model.plan.bounds[index],
        index,
        prefix,
        suffix,
      )
    })
  } else {
    None
  }
  let providers = if count == 1 { 1 } else { 0 }
  match self.file_source {
    Some(sources) => {
      let selected = prepare_local_native_model_file_request_module(
        self.original,
        business.file,
        parent,
        input,
        model.program,
        request,
        compiled,
        definition,
        model.plan.compilation,
        sources,
        self.installed_contracts,
        providers,
        component_factory,
        components_factory,
      )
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
          model.plan.compilation,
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
  }
}

///|
fn LocalCommandBusinessPreparation::prepare_model_run(
  self : Self,
  model : LocalCommandModelCompilation,
  request : @run_host.ClientRequestIdentity,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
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
    let count = model.plan.graphs.length()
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
    let plan = self.original.require_model_plan(
      model.plan.prepare_managed_model_plan(
        parent, input, selected, request, compiled, definition,
      ),
    )
    let quantities = native_model_plan_quantities(model.plan.graphs)
    let owner = self.original.require_model_plan(
      @local_host.prepare_original_model_read_ownership(
        parent,
        input,
        plan,
        compiled,
        definition,
        model.plan.graphs,
        quantities,
      ),
    )
    // Retain the original Read owner before returning the Request body.
    business.model_run = Some({ owner, requirements, })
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
      owner.begin_managed_run(parent, request),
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
// The transport policy derives these same totals from each exact contract.
// Common still applies each member's separate attempt and cumulative guards.
fn native_model_plan_quantities(
  graphs : Array[@run_host.ClientInferPlanGraph],
) -> @initial_resources.QuantityAmounts raise ClientStop {
  @local_host.native_model_plan_quantities(graphs).unwrap_or_else(() => {
    stop("LocalOriginalModelBoundsUnavailable")
  })
}

///|
type LocalNativeMockEffectProposalIssue = @local_host.NativeLocalEffectProposalIssue

///|
type LocalNativeMockEffectPlan = @local_host.NativeLocalFileEffectWork

///|
fn LocalCommandBusinessPreparation::prepare_mock_effect_plan(
  self : LocalCommandBusinessPreparation,
  first : @local_host.NativeLocalEffectCompilation,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    self.original.journal is Some(journal) &&
    physical_equal(journal, self.capture) &&
    self.original.journal_read_open &&
    !business.active &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_body is Some(@local_host.Effect(borrow)) &&
    business.request_run is None &&
    business.effect_model is None &&
    first.matches_model_work_before_store(business.model_work) &&
    (
      !first._retained_models.is_empty() ||
      (
        first._retained_models.is_empty() &&
        first.model_compiled is None &&
        (!first._retained_sources.is_empty() || first.is_source_free_create())
      )
    ) &&
    self.original.project is Some(project) &&
    project.mock_declarations is Some(mock) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  // Borrow the immutable protocol bodies while the original Journal Read is
  // entered. Request entry suspends that Read, so only the borrowed DATA may
  // cross into the Request. Common still selects the route from the Program.
  let query_contracts = if !first._retained_sources.is_empty() {
    guard self.original.runtime is Some(runtime) else {
      stop("PackagedLocalRuntimeChanged")
    }
    match runtime.query_contract_assets() {
      Ok(contracts) => contracts
      Err(issue) => {
        self.original.retain_primary(CommandRuntime(issue))
        stop("PackagedLocalRuntimeChanged")
      }
    }
  } else {
    None
  }
  self.original.with_business_request(self.capture, () => {
    guard mock.write_installations is Some(installations) else {
      stop("LocalOriginalEffectImplementationUnavailable")
    }
    let record_bytes = native_mock_effect_record_bytes(installation)
    let adopted = first.adopt_file_effect_work(
      parent,
      input,
      borrow,
      installations,
      self.installed_contracts,
      record_bytes,
      state => business.effect_model = Some(state),
      () => business.request_body = None,
      query_contracts~,
      model_work=business.model_work,
    ) catch {
      TargetUnavailable => stop("LocalOriginalEffectImplementationUnavailable")
      CapacityUnavailable | ModelDemand(ExecutionCapacity) =>
        stop("LocalOriginalEffectCapacityUnavailable")
      ModelDemand(PublicationCapacity) =>
        stop("LocalOriginalModelPublicationCapacityUnavailable")
      ModelUnavailable | ModelDemand(Managed) =>
        stop("LocalOriginalEffectPlanUnavailable")
      HttpSourceUnavailable => stop("LocalOriginalModelHttpEffectUnavailable")
      Managed(issue) => {
        if first._retained_models.is_empty() {
          self.original.retain_primary(
            CommandBusinessEffectProposals(Managed(issue)),
          )
        }
        stop("LocalOriginalEffectPlanUnavailable")
      }
    }
    match adopted {
      Ok((_, run)) => business.request_run = Some(run)
      Err(Plan(_) | Body(_) | Adoption(_)) =>
        stop("LocalOriginalEffectPlanUnavailable")
      Err(ModelBounds) => stop("LocalOriginalModelBoundsUnavailable")
      Err(ModelScope(_)) => stop("LocalOriginalModelScopeUnavailable")
    }
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
  })
}

///|
fn LocalCommandBusinessPreparation::select_registered_effect_inputs(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
) -> @local_host.NativeRegisteredEffectInputs raise ClientStop {
  guard self.original.runtime is Some(runtime) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let site = self.original.file.effect_source_site(self.site)
  let declarations = match self.original.file.declared_sources() {
    Some(_) as declared => declared
    None =>
      self.original.project
      .bind(project => project.mock_declarations)
      .bind(original => {
        guard !original.closing && !original.retired && original.sources_started else {
          return None
        }
        Some(
          @local_host.native_local_project_file_sources(
            original.sources,
            original.file_sources,
          ),
        )
      })
  }
  let readers = self.original.file.request_source_readers(
    Some(self.configuration.sources),
    self.capture,
    site,
    declarations~,
  )
  let query_contracts = match
    @local_host.borrow_native_local_registered_effect_query_contracts(
      runtime, prepared,
    ) {
    Ok(selection) => selection
    Err(issue) => {
      self.original.retain_primary(
        CommandBusinessEffectProposals(Managed(issue)),
      )
      stop("LocalOriginalSourceUnavailable")
    }
  }
  self.original.with_business_request(self.capture, () => {
    match
      @local_host.select_native_local_registered_effect_inputs(
        prepared,
        query_contracts,
        declarations,
        readers,
        reference => site.bind(original => (original.describe)(reference)),
        self.installed_contracts,
      ) {
      Ok(inputs) => inputs
      Err(issue) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalOriginalSourceUnavailable")
      }
    }
  })
}

///|
fn LocalCommandBusinessPreparation::prepare_registered_effect_plan(
  self : Self,
  first : @local_host.NativeLocalEffectCompilation,
  selected : @local_host.NativeRegisteredEffectPlan,
  sources : @local_host.NativeRegisteredEffectInputs,
) -> Bool raise ClientStop {
  guard self.original.runtime is Some(runtime) &&
    runtime.installed_assets() is Ok((assets, _)) &&
    self.original.business is Some(business) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_body is Some(@local_host.Effect(body)) &&
    business.effect_model is None &&
    business.request_run is None &&
    first.matches_model_work_before_store(business.model_work) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let site = self.original.file
    .effect_source_site(self.site)
    .map(site => (site, () => !self.original.closing && !self.original.closed))
  self.original.with_business_request(self.capture, () => {
    match
      selected.adopt_work(
        first,
        parent,
        input,
        body,
        sources,
        self.installed_contracts,
        assets,
        work => business.effect_model = Some(work),
        () => business.request_body = None,
        model_work=business.model_work,
        site~,
      ) {
      Ok((_, run)) => business.request_run = Some(run)
      Err(Plan(issue)) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalOriginalEffectPlanUnavailable")
      }
      Err(_) => stop("LocalOriginalEffectPlanUnavailable")
    }
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
  })
  true
}

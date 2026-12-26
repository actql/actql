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
      first._retained_models.length() == 1 ||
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
  let query_contracts = if first._retained_models.is_empty() &&
    !first._retained_sources.is_empty() {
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
      model_work=Some(() => {
        // The command slot owns the opened component through its cleanup ACK.
        if business.model_work is [work] {
          Some(work)
        } else {
          None
        }
      }),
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
fn LocalCommandBusinessPreparation::prepare_registered_effect_plan(
  self : Self,
  first : @local_host.NativeLocalEffectCompilation,
  selected : @local_host.NativeRegisteredEffectPlan,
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
  let catalog_readers = if self.configuration.sources.resident() is Some(_) {
    Some(
      business.file.request_source_readers(
        Some(self.configuration.sources),
        self.capture,
        self.site,
        declarations=self.file_source,
      ),
    )
  } else {
    None
  }
  let site = self.site.map(site => {
    (site, () => !self.original.closing && !self.original.closed)
  })
  let query_contracts = if first._retained_sources.is_empty() &&
    catalog_readers is None &&
    site is None {
    None
  } else {
    match runtime.query_contract_assets() {
      Ok(contracts) => contracts
      Err(issue) => {
        self.original.retain_primary(CommandRuntime(issue))
        stop("PackagedLocalRuntimeChanged")
      }
    }
  }
  self.original.with_business_request(self.capture, () => {
    match
      selected.adopt_work(
        first,
        parent,
        input,
        body,
        query_contracts,
        self.installed_contracts,
        assets,
        work => business.effect_model = Some(work),
        () => business.request_body = None,
        model_work=Some(() => business.model_work.get(0)),
        catalog_readers~,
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

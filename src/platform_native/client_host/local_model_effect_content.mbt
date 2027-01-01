///|
pub(all) suberror NativeLocalFileEffectContentIssue {
  Preparation(String)
  Source(String, @row_file.NativeRelationFileIssue)
  Model(String, NativeClientMockModelIssue)
}

///|
fn[T] refuse_model_effect_content(
  code : String,
) -> T raise NativeLocalFileEffectContentIssue {
  raise NativeLocalFileEffectContentIssue::Preparation(code)
}

///|
// Existing installed-local policy identities, not grants or evidence that an
// I/O completed. Actual Store persistence/confirmation supplies availability.
fn native_lookup_content_binding(
  definition : @publication.PublicationContract,
  request : @host.ClientRequestIdentity,
  namespace_id : String,
  target : String,
  keyed : @host.ClientKeyedAcquisition,
) -> String? {
  let scope = @host.client_request_authority_scope_cid(request)
  guard @host.local_keyed_captured_content_binding(
      definition, keyed, namespace_id, target, scope, scope,
    )
    is Ok(binding) &&
    binding.expires_at is Some(expires) else {
    return None
  }
  local_project_mock_relation_wire({
    "content_store_id": Json::string(binding.content_store_id),
    "content_store_cid": Json::string(binding.content_store_cid),
    "workspace_scope_cid": Json::string(binding.workspace_scope_cid),
    "storage_scope": Json::string(binding.storage_scope),
    "retention_class": Json::string(binding.retention_class),
    "expires_at": Json::string(expires),
    "availability_evidence_cid": Json::string(binding.availability_evidence_cid),
    "effective_data_policy_cid": Json::string(binding.effective_data_policy_cid),
    "data_classification": Json::string(binding.data_classification),
    "issuer_contract_cid": Json::string(binding.issuer_contract_cid),
    "capture_authority_cid": Json::string(binding.capture_authority_cid),
  }).to_option()
}

///|
type NativeLiveEffectLookupRead = (
  NativeLocalStoreOperation,
  NativeLocalRunPolicyBinding,
  NativeValuesWorkStart,
)

///|
priv enum NativeEffectLookupStart {
  FirstEffectLookup
  ResumedEffectLookup(NativeEffectModelResume)
}

///|
priv enum NativeEffectModelLookupReader {
  DeclaredLookup(LocalProjectMockFileSource, LocalProjectMockFileBinding)
  SiteLookup(NativeLocalSiteKeyedPlan?)
}

///|
// The checked response View selects a single authority for this occurrence.
// Access still verifies the current Account on every borrow or journal write.
priv struct NativeEffectModelLookupSource {
  item : NativeModelLookupOccurrence
  origin : NativeModelContentOrigin
  profile : @publication.PublicationContract
  physical : (String, String)
  reader : NativeEffectModelLookupReader
  access : NativeLocalRelationOriginalAccess
}

///|
type NativeModelKeyedCapture = async (
  @strategy.CapturedEffectRunDAG,
  Int32,
  NativeModelLookupOccurrence,
  @strategy.CapturedManagedRelationRead,
) -> Unit raise Error

///|
fn NativeLocalFileEffectWork::model_lookup_source(
  self : Self,
  item : NativeModelLookupOccurrence,
  files : Array[LocalProjectMockFileSource]?,
  base : NativeLocalValuesOriginalAccess,
) -> NativeEffectModelLookupSource raise NativeLocalFileEffectContentIssue {
  let unavailable = "LocalOriginalModelKeyedPlanUnavailable"
  guard @host.client_infer_occurrence_keyed_source_identity(
      item.graph.occurrence,
    )
    is Some((content_ref, cid)) &&
    @host.client_infer_plan_native_keyed_read_profile(item.graph)
    is Some(profile) else {
    refuse_model_effect_content(unavailable)
  }
  let origins : NativeLocalListingOrigins = self.acquisition.recovery.map_or(
    { project: None, declared: files, },
    recovered => recovered.0,
  )
  let selected = origins.content_origin(content_ref, cid)
  let sites = self.acquisition.bound_inputs.bind(inputs => inputs.sites)
  let site_view = match sites {
    Some(original) =>
      match original.checked_view(content_ref, cid) {
        Ok(view) => view
        Err(_) => refuse_model_effect_content(unavailable)
      }
    None => None
  }
  let (origin, physical, reader, source) = match (selected, site_view) {
    (Some({ declared: Some((file, binding)), .. } as origin), None) => {
      guard @publication.publication_contract_json(origin.profile) ==
        @publication.publication_contract_json(profile) &&
        origin.physical_source() is Some(physical) else {
        refuse_model_effect_content(unavailable)
      }
      (
        origin,
        physical,
        DeclaredLookup(file, binding),
        DeclaredEffectLookupSource(
          file._retained_original._retained_connection,
          binding.content.resource,
        ),
      )
    }
    (selected, Some({ profile: site, port, .. })) => {
      guard selected.map_or(true, original => {
          original.declared is None &&
          physical_equal(original.declaration, site.declaration)
        }) &&
        @rows.row_declaration_view(site.declaration, content_ref) is Some(view) &&
        @rows.row_declaration_file_read_physical_source(
          site.declaration,
          profile,
        )
        is Some(physical) else {
        refuse_model_effect_content(unavailable)
      }
      let plan = match port {
        None => None
        Some(port) => {
          guard select_native_local_site_keyed_plan(port, item.keyed)
            is Ok(plan) &&
            physical_equal(plan.declaration, site.declaration) &&
            plan.resource == view.resource else {
            refuse_model_effect_content(unavailable)
          }
          Some(plan)
        }
      }
      (
        { declaration: site.declaration, profile, declared: None, },
        physical,
        SiteLookup(plan),
        RegisteredEffectKeyedSource({
          resource: view.resource,
          authority: site.source_authority(),
        }),
      )
    }
    _ => refuse_model_effect_content(unavailable)
  }
  { item, origin, profile, physical, reader, access: { base, source, }, }
}

///|
fn NativeLocalFileEffectWork::prepare_model_lookup_sources(
  self : Self,
  items : Array[NativeModelLookupOccurrence],
  files : Array[LocalProjectMockFileSource]?,
  read : NativeLiveEffectLookupRead,
) -> Array[NativeEffectModelLookupSource] raise Error {
  let (operation, policy, start) = read
  if items.is_empty() {
    return []
  }
  guard operation.registered_effect_original_access(
      start,
      policy,
      self.first.definition,
    )
    is Some(base) else {
    refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
  }
  let selected = Array(capacity=items.length())
  for item in items {
    let source = self.model_lookup_source(item, files, base)
    if source.access.require_current_effect_source(start) is Err(issue) {
      raise before_effect_source_acquisition(issue)
    }
    selected.push(source)
  }
  selected
}

///|
/// Capture checked keyed Content for the accepted Model using its original File
/// sources and Store. Each durable activation and page belongs to that Work.
fn[ScopeIssue] NativeLocalFileEffectWork::model_content_capture(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  scopes : Array[@host.ClientModelReadScope],
  sources : Array[NativeEffectModelLookupSource],
  work : NativeClientMockModelWork,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  record_bytes : Int32,
  read : NativeLiveEffectLookupRead,
  start : NativeEffectLookupStart,
  connection : String,
  adoption_cid : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> NativeModelKeyedCapture? raise Error {
  guard self.model_lookups.is_empty() else {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  }
  if sources.is_empty() {
    return None
  }
  self.model_lookups = sources.map(source => source.item)
  for source in sources {
    self.lookup_holdings.push(source.item.holding)
  }
  Some(async fn(host, offset, item, borrow_managed) raise Error {
    guard sources.get(offset) is Some(source) &&
      physical_equal(source.item, item) &&
      scopes.get(item.model) is Some(scope) &&
      self.first._retained_models.get(item.model) is Some(original) &&
      physical_equal(original.graph, item.graph) &&
      item.holding.val is None else {
      refuse_model_effect_content("LocalOriginalModelContentUnavailable")
    }
    self.capture_model_content_in_original_read(
      journal, run, scope, host, source, work, store, installation, record_bytes,
      read, start, connection, adoption_cid, ports, borrow_managed,
    )
    ports.with_request(journal, () => {
      guard item.holding.val is Some(lookup) &&
        @local.bind_installed_effect_managed_keyed_host(
          run,
          host,
          lookup,
          item.graph,
        )
        is Ok(_) else {
        refuse_model_effect_content("LocalOriginalContentAssemblyUnavailable")
      }
    })
  })
}

///|
async fn[ScopeIssue] NativeLocalFileEffectWork::capture_model_content_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  scope : @host.ClientModelReadScope,
  host : @strategy.CapturedEffectRunDAG,
  source : NativeEffectModelLookupSource,
  work : NativeClientMockModelWork,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  record_bytes : Int32,
  read : NativeLiveEffectLookupRead,
  start : NativeEffectLookupStart,
  connection : String,
  adoption_cid : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  borrow_managed : @strategy.CapturedManagedRelationRead,
) -> Unit raise Error {
  let { item, origin, profile, physical, reader, access, } = source
  let (operation, policy, live) = read
  let keyed = item.keyed
  let first = self.first
  let limits = first._retained_models[item.model]._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  })
  let require_source = fn() raise Error {
    guard !work.closing &&
      !work.closed &&
      physical_equal(work.capture, journal) &&
      @host.client_request_identity_relation(live.request(), work.request)
      is SameRequest else {
      refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
    }
    if access.require_current_effect_source(live) is Err(issue) {
      raise before_effect_source_acquisition(issue)
    }
  }
  require_source()
  let dag = @strategy.captured_effect_run_dag(host)
  let graph = @strategy.captured_dag_graph(dag)
  guard @host.bound_client_keyed_source_port(keyed, graph)
    is Some((ordinal, slot, decisions)) &&
    slot.consumer == item.at.1 &&
    decisions.at(ordinal) is Some(decision) &&
    decisions.lookup_left_acquisitions(ordinal) is Some(lineage) else {
    refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
  }
  let restoring = match start {
    FirstEffectLookup => None
    ResumedEffectLookup(recovery) => {
      guard recovery.matches_work(work) && self.acquisition.recovery is Some(_) else {
        refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
      }
      match
        recovery.source_captures().observe_source(decision.occurrence_address()) {
        Ok(SavedSourceBody(_)) => Some(recovery)
        Ok(UnopenedSource) if recovery.original is ApprovedEffectModel(claim, _) &&
          claim.permits_entry => None
        _ =>
          refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
      }
    }
  }
  let row_at = index => {
    self.acquisition.direct_receipts
    .get(index)
    .bind(receipt => receipt.row_input())
  }
  let source_at = rank => {
    lineage
    .get(rank)
    .bind(acquisition => decisions.at(acquisition))
    .bind(@strategy_view.SourceDecision::direct_read_index)
  }
  let inputs = Array(capacity=lineage.length())
  for rank in 0..<lineage.length() {
    guard source_at(rank).bind(row_at) is Some(row) else {
      refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
    }
    inputs.push(row)
  }
  let left = ports.with_request(journal, () => {
    match
      @local.prepare_installed_original_composed_keyed_host_input_left(
        run,
        scope,
        compiled,
        first.definition,
        item.graph,
        keyed,
        row_at,
        host,
        limits.input.rows.operation_entries,
        limits.identity.wire.max_bytes,
        Some(borrow_managed),
      ) {
      Ok(left) => left
      Err(issue) => {
        observe_native_model_keyed_left_preparation_failure(issue)
        refuse_model_effect_content("LocalOriginalModelKeyedLeftUnavailable")
      }
    }
  })
  let (
    preparation,
    response_retention,
    source_completed_at,
    rows,
    binding_wire,
    response_bytes,
  ) = ports.with_request(journal, () => {
    let rows = @host.client_keyed_left_read_rows(left).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalModelKeyedLeftUnavailable")
    })
    let capacity = @sourceviews.keyed_source_capacity(
      @host.client_keyed_acquisition_facts(keyed),
    )
    let response_bytes = @environment.lookup_capacity_response_bytes_per_page(
      capacity,
    )
    guard response_bytes > 0L && response_bytes <= 2147483647L else {
      refuse_model_effect_content("LocalOriginalModelKeyedCapacityUnavailable")
    }
    // Preserve the original finite whole-input codec policy. A number of
    // future keys times their per-page maxima is neither current material
    // nor an input limit. The SAME lookup grows its actual construction.
    let lookup = @host.start_client_original_composed_keyed_lookup_input(
      left,
      limits.identity.wire.max_bytes,
      limits.output_work,
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalModelKeyedLookupUnavailable")
    })
    item.holding.val = Some(lookup)
    let preparation = NativeLookupPreparation::{
      lookup,
      request: first.request,
      retention: installation.retention,
      issuer: adoption_cid,
      bounds: limits,
      record_bytes,
    }
    let prepared = preparation.prepare_evidence(
      first.definition,
      inputs.length(),
      rank => {
        guard inputs.get(rank) is Some(input) &&
          @host.client_keyed_native_source_index(lookup, rank) is Some(index) &&
          self.acquisition.direct_receipts.get(index) is Some(receipt) else {
          return Err(SourceBinding("LocalOriginalSourceCaptureUnavailable"))
        }
        let (original, captured) = match receipt {
          RestoredEffectSource(saved) => {
            guard saved.matches_plan(self._retained_plan, index) else {
              return Err(
                SourceBinding("LocalOriginalLookupSourceEvidenceUnavailable"),
              )
            }
            (
              saved.original,
              @host.SavedInput(
                input,
                saved.started,
                saved.logical,
                saved.evidence,
              ),
            )
          }
          LiveEffectSource(_, original, _) =>
            match original {
              BorrowedQueryEffectInput(origin, requirement) =>
                (
                  @host.Query(requirement),
                  @host.BorrowedQuery(input, (
                    identity,
                    logical,
                    authority,
                    policy,
                    at,
                    before_body,
                  ) => {
                    origin
                    .query_publication_evidence(
                      identity,
                      logical,
                      authority,
                      policy,
                      at,
                      before_body~,
                    )
                    .to_option()
                  }),
                )
              WholeEffectInput(source, acquisition) => {
                guard @rows.row_captured_input_live_capture(input)
                  is Some(capture) else {
                  return Err(
                    SourceBinding("LocalOriginalSourceCaptureUnavailable"),
                  )
                }
                (@host.Whole(source), @host.LiveWhole(capture, acquisition))
              }
              QueryEffectInput(acquisition, _) => {
                guard @rows.row_captured_input_live_capture(input)
                  is Some(capture) else {
                  return Err(
                    SourceBinding("LocalOriginalSourceCaptureUnavailable"),
                  )
                }
                (
                  @host.Query(@rows.row_acquisition_requirement(acquisition)),
                  @host.LiveQuery(capture, acquisition),
                )
              }
            }
        }
        Ok((original, captured, receipt.completed()))
      },
    )
    let (response_retention, source_completed_at) = match prepared {
      Ok(value) => value
      Err(SourceProof(code, issue)) =>
        raise NativeLocalFileEffectContentIssue::Source(
          code,
          @row_file.Lookup(issue),
        )
      Err(SourceBinding(code)) => refuse_model_effect_content(code)
    }
    (
      preparation,
      response_retention,
      source_completed_at,
      rows,
      native_lookup_content_binding(
        first.definition,
        first.request,
        installation.namespace_id,
        installation.store_authority_cid,
        keyed,
      ).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
      }),
      response_bytes.to_int(),
    )
  })
  let schedule = match restoring {
    None => ObserveLookup(ports.clock)
    Some(_) => ReconstructLookup
  }
  preparation.prepare_requests(profile, schedule, rows, step => {
    ports.with_request(journal, () => {
      step() catch {
        NativeLookupPlanRefusal::RequestPlan(code, _) =>
          refuse_model_effect_content(code)
        issue => raise issue
      }
    })
  })
  let lookup = preparation.lookup
  if restoring is Some(recovery) {
    guard self.acquisition.recovery is Some((origins, inputs)) else {
      refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    }
    let current = () => {
      self.read_lifetime.is_live() && (ports.execution_current)()
    }
    guard origins.select_lookup_listing(
        origin,
        @strategy.host_task_steps(0, lineage.length()).map(rank => {
          @host.client_keyed_native_source_index(lookup, rank)
        }),
        index => {
          guard inputs.ordered.get(index) is Some((source, _)) &&
            self.acquisition.direct_receipts.get(index)
            is Some(RestoredEffectSource(saved)) else {
            return Err(())
          }
          guard source.source_read_declaration() is Some(declaration) else {
            return Ok(None)
          }
          guard native_recovered_source_view(saved.original, Some(declaration))
            is Some(view) else {
            return Err(())
          }
          Ok(Some(view))
        },
        first.request,
        current,
      )
      is Some((index, listing, resource)) &&
      inputs.ordered.get(index) is Some((source, _)) else {
      refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
    }
    let account = match source {
      DeclaredFile(file) => file._retained_source._retained_connection
      SiteRows(site) => site.profile.connection
      ResidentQuery(_) =>
        refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
    }
    let check = fn() raise Error {
      require_source()
      if work.require_source_in_original_read(
          connection,
          account,
          listing.resource,
          https_write=policy.configured_https_write().map(pair => pair.1),
        )
        is Err(issue) {
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalSourceAuthorizationUnavailable", issue,
        )
      }
    }
    check()
    item.physical = Some(physical)
    self.restore_model_content(
      journal, run, work, recovery, connection, item, lookup, store, installation,
      resource, source_completed_at, ports,
    )
    check()
    return
  }
  let site_plan = match reader {
    DeclaredLookup(_, _) => None
    SiteLookup(Some(site)) => Some(site)
    SiteLookup(None) =>
      refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
  }
  guard item.physical is None else {
    refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
  }
  item.physical = Some(physical)
  let live_site = if site_plan is Some(site) && rows > 0 {
    guard @local.installed_effect_source_acquisition_ledger(
        run,
        self._retained_prepared,
        first.request,
      )
      is Ok(ledger) else {
      refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
    }
    let original = self.open_original_keyed_site(
      journal,
      operation,
      policy,
      store,
      live,
      access,
      () => self.read_lifetime.is_live() && (ports.owner_current)(),
    )
    let reads = inputs.map(@rows.row_captured_input_original_read)
    let sources = inputs.filter_map(@rows.row_captured_input_source)
    guard sources.length() == inputs.length() &&
      reads.length() == inputs.length() else {
      refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
    }
    Some((site, original, operation, ledger, reads, sources))
  } else {
    None
  }
  let inside_run = keyed_run_window(first.definition)
  let protection = if rows == 0 {
    None
  } else {
    guard physical_equal(work.capture, journal) else {
      refuse_model_effect_content("LocalOriginalRawRetentionUnavailable")
    }
    let key = match work.lookup_raw_key_in_original_read(store, live) {
      Ok(key) => key
      Err(issue) =>
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalOriginalRawRetentionUnavailable", issue,
        )
    }
    Some(
      ports.with_request(journal, () => {
        match store.prepare_lookup_raw_protection(journal.crypto, key) {
          Ok(protection) => protection
          Err(issue) =>
            raise NativeLocalFileEffectContentIssue::Model(
              "LocalOriginalRawRetentionUnavailable",
              Store(issue),
            )
        }
      }),
    )
  }
  let first_entry = work.lookup_entries
    .map(entries => entries.length())
    .unwrap_or(0)
  let receipt_start = match
    access.enter_source_acquisition(live, decisions, ordinal) {
    Ok(value) => value
    Err(issue) =>
      raise NativeLocalDirectFileEffectIssue::Authority(
        OriginalOperation(issue),
      )
  }
  for _ in 0..<rows {
    let (request, selected_file) = ports.with_request(journal, () => {
      let row = @host.client_keyed_lookup_next_planned_row(lookup).unwrap_or_else(() => {
          refuse_model_effect_content(
            "LocalOriginalModelKeyedBatchPlanUnavailable",
          )
        },
      )
      let request = @host.client_keyed_lookup_planned_request(lookup, row).unwrap_or_else(() => {
          refuse_model_effect_content(
            "LocalOriginalModelKeyedRequestUnavailable",
          )
        },
      )
      let original = @host.client_keyed_request_value(request, keyed).unwrap_or_else(() => {
          refuse_model_effect_content(
            "LocalOriginalModelKeyedRequestUnavailable",
          )
        },
      )
      guard @sourceviews.keyed_row_request_field(original, "resource")
        is Some(field) &&
        field.value is @values.Reference(reference) else {
        refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
      }
      if site_plan is Some(_) {
        return (request, None)
      }
      guard reader is DeclaredLookup(file, binding) &&
        (file._retained_resolve_identity)(binding, reference) is Some(_) else {
        refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
      }
      (request, Some((file, binding)))
    })
    if selected_file is Some(_) {
      require_source()
    }
    let cached = ports.with_request(journal, () => {
      @host.find_client_keyed_lookup_response(lookup, request).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalContentCacheUnavailable")
      })
    })
    if cached >= 0 {
      ports.with_request(journal, () => {
        @host.reuse_client_keyed_lookup_response(lookup, request, cached).unwrap_or_else(() => {
            refuse_model_effect_content("LocalOriginalContentCacheUnavailable")
          },
        )
        let mut copied = false
        while !copied {
          copied = @host.advance_client_keyed_lookup_input(lookup, 31).unwrap_or_else(() => {
              refuse_model_effect_content(
                "LocalOriginalContentAssemblyUnavailable",
              )
            },
          )
        }
      })
      continue
    }
    let activate = fn() raise Error {
      let activation = ports.with_request(journal, () => {
        @host.prepare_client_keyed_native_activation(
          lookup,
          request,
          first.request,
          adoption_cid,
          (ports.clock)(),
          native_file_monotonic_now(),
          16384,
          1024,
          20,
        ).unwrap_or_else(() => {
          refuse_model_effect_content(
            "LocalOriginalLookupActivationUnavailable",
          )
        })
      })
      match
        work.persist_lookup_activation_for_graph(activation, item.graph, {
          start: live,
          entry: receipt_start,
        }) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectContentIssue::Model(
            "LocalOriginalLookupActivationUnavailable", issue,
          )
      }
    }
    let response = if live_site
      is Some((site, access, operation, ledger, reads, sources)) {
      let { publisher, stopped, current, http, .. } = access
      let retain = close => self.acquisition.site_returns.push(close)
      let raw : NativeLocalLookupResponseOriginal = {
        work,
        source: { start: live, entry: receipt_start, },
        request,
        retention: response_retention,
        binding: binding_wire,
        store,
        protection: protection.unwrap(),
        ledger,
        current,
        retain,
        clock: ports.clock,
        original: None,
      }
      activate()
      let captured = match
        operation.with_original_controlled_work(
          publisher.namespace_id,
          @host.client_request_authority_scope_cid(first.request),
          @publication.publication_contract_identity(first.definition),
          async fn() -> Result[@rows.RowKeyedSourceCapture, Error] noraise {
            read_site_keyed_response(
              site,
              compiled,
              publisher,
              sources,
              reads,
              lookup,
              request,
              ledger,
              31,
              current,
              http,
              async fn() noraise {
                @async.sleep(0)
                current()
              },
              retain,
              inside_run,
              Some((bytes, digest, limits) => raw.record(bytes, digest, limits)),
            ).map_err(issue => {
              match issue {
                SiteReadFailure(failure) =>
                  NativeLocalFileEffectAcquisitionIssue::SiteRefused(failure)
                _ => NativeLocalFileEffectAcquisitionIssue::KeyedSource(issue)
              }
            })
          },
          issue => NativeLocalDirectFileEffectIssue::Store(issue),
          stop=Some(() => stopped.val = true),
        ) {
        Ok(value) => value
        Err(issue) => raise issue
      }
      guard raw.original is Some(_) && current() else {
        refuse_model_effect_content("LocalOriginalRawRetentionUnavailable")
      }
      let page = ports.with_request(journal, () => {
        match raw.prepare_page(captured, limits, record_bytes) {
          Ok(value) => value
          Err(issue) =>
            raise NativeLocalFileEffectContentIssue::Source(
              "LocalOriginalLookupPageUnavailable",
              @row_file.Lookup(issue),
            )
        }
      })
      if raw.persist_page(page, item.graph) is Err(issue) {
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalOriginalLookupPageAdoptionUnavailable", issue,
        )
      }
      () => Ok(captured)
    } else {
      let (file, binding) = selected_file.unwrap()
      let content = ports.with_request(journal, () => {
        let physical_provider = binding._retained_provider
        // Keyed limits reuse the admitted file policy. The full typed catalogue
        // still owns the exact request keys, cardinality and response schema.
        let file_limits = local_project_mock_file_limits()
        let read = @local.begin_installed_managed_model_keyed_source_read(
          run,
          keyed,
          request,
          file._retained_original._retained_declaration,
          {
            page: {
              max_bytes: response_bytes,
              max_nodes: file_limits.page.max_nodes,
              max_depth: file_limits.page.max_depth,
              max_rows: 1,
            },
            retention: {
              max_nodes: file_limits.page.max_nodes,
              max_depth: file_limits.page.max_depth,
              max_text_bytes: file_limits.page.max_bytes,
              max_work: file_limits.max_work,
            },
            request: {
              max_work: file_limits.max_work,
              max_pairs: file_limits.page.max_nodes,
              values: {
                max_nodes: file_limits.page.max_nodes,
                max_depth: file_limits.page.max_depth,
                max_text_bytes: file_limits.page.max_bytes,
              },
            },
            wire: {
              max_bytes: file_limits.page.max_bytes,
              max_nodes: file_limits.page.max_nodes,
              max_depth: file_limits.page.max_depth,
              max_columns: binding.content.fields.length(),
              max_order_work: file_limits.max_work,
            },
          },
        ).unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalModelKeyedReadUnavailable")
        })
        self.keyed_reads.push(@checkpoint.EffectReadGate::hold(read))
        let acquisition = @local.installed_keyed_source_read_acquisition(read).unwrap_or_else(() => {
            refuse_model_effect_content(
              "LocalOriginalModelKeyedReadUnavailable",
            )
          },
        )
        let input = @row_file.prepare_native_relation_file_content_input(
          compiled,
          first.definition,
          keyed,
          request,
          store,
          {
            name: binding._retained_name,
            version: binding._retained_version,
            media_type: binding._retained_media_type,
            path: binding._retained_path,
          },
          binding._retained_content_utf8,
          binding_wire,
          {
            max_bytes: file_limits.page.max_bytes,
            max_nodes: file_limits.page.max_nodes,
            max_depth: file_limits.page.max_depth,
            max_text_units: file_limits.page.max_bytes,
          },
          file_limits.page.max_bytes,
          native_file_monotonic_now,
          ports.clock,
          reference => (file._retained_resolve_identity)(binding, reference),
          read_profile=Some(binding._retained_read_profile),
        ).unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalContentInputUnavailable")
        })
        let content = match
          @row_file.prepare_native_managed_relation_file_keyed_capture(
            ports.arena,
            ports.execution,
            file._retained_original._retained_declaration,
            binding.content.source_ref,
            read,
            acquisition,
            physical_provider,
            file._retained_issuer,
            "native-mock-content",
            content=Some(input),
            root_primitives?=ports.root_primitives,
          ) {
          Ok(value) => {
            self.acquisition.sources.push(value)
            value
          }
          Err(issue) => {
            self.acquisition.source_failures.push(issue)
            raise NativeLocalFileEffectContentIssue::Source(
              "LocalOriginalContentCaptureUnavailable",
              issue.issue(),
            )
          }
        }
        content
        .bind_lookup_raw_retention(response_retention, protection.unwrap())
        .unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalRawRetentionUnavailable")
        })
        content
      })
      activate()
      let mut complete = false
      while !complete {
        require_source()
        complete = ports.with_request(journal, () => {
          match content.advance(31) {
            Ok(value) => value
            Err(issue) => {
              self.acquisition.source_failures.push(issue)
              raise NativeLocalFileEffectContentIssue::Source(
                "LocalOriginalContentAdvanceUnavailable",
                issue.issue(),
              )
            }
          }
        })
      }
      let page = ports.with_request(journal, () => {
        match
          content.prepare_keyed_page_original(
            limits.identity.rows,
            limits.output_values,
            limits.identity.wire,
            limits.identity.logical_wire,
            limits.identity.schema,
            limits.identity.work,
            limits.identity.workspace,
            record_bytes,
            limits.identity.wire.max_nodes,
            limits.identity.wire.max_depth,
          ) {
          Ok(value) => value
          Err(issue) => {
            self.acquisition.source_failures.push(issue)
            raise NativeLocalFileEffectContentIssue::Source(
              "LocalOriginalLookupPageUnavailable",
              issue.issue(),
            )
          }
        }
      })
      match
        work.persist_original_lookup_page(
          page,
          { start: live, entry: receipt_start, },
          () => {
            content.keyed_captured_page_matches(
              page,
              work.request,
              work.compiled,
              work.definition,
              item.graph,
            )
          },
        ) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectContentIssue::Model(
            "LocalOriginalLookupPageAdoptionUnavailable", issue,
          )
      }
      // The Journal adoption ran outside the retained execution. Borrow the
      // original capture only after re-entering it for response assembly.
      () => content.keyed_capture()
    }
    ports.with_request(journal, () => {
      let captured = response().unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalContentCaptureUnavailable")
      })
      @local.begin_client_original_keyed_lookup_response(
        keyed, lookup, request, captured,
      ).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalContentResponseUnavailable")
      })
      let mut copied = false
      while !copied {
        copied = @host.advance_client_keyed_lookup_input(lookup, 31).unwrap_or_else(() => {
            refuse_model_effect_content(
              "LocalOriginalContentAssemblyUnavailable",
            )
          },
        )
      }
    })
  }
  ports.with_request(journal, () => {
    if live_site is Some((_, access, _, _, _, _)) {
      guard @host.bind_client_keyed_response_read(
        keyed,
        lookup,
        access.with_response_read,
      ) else {
        refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
      }
    }
    if finish_native_model_lookup_publication(
        lookup,
        ports.clock,
        item.physical,
      )
      is Err(issue) {
      raise NativeLocalFileEffectContentIssue::Source(
        "LocalOriginalContentAssemblyUnavailable",
        @row_file.Lookup(issue),
      )
    }
  })
  guard @host.client_keyed_lookup_native_completion(lookup) is Some(done) &&
    @publication.model_lookup_receipt_interval(done.receipt)
    is Some((_, completed)) else {
    refuse_model_effect_content("LocalOriginalContentAssemblyUnavailable")
  }
  let capture = ports.with_request(journal, () => {
    match
      receipt_start.seal_lookup(
        lookup,
        work.request,
        first.definition,
        work.lookup_entries.map(entries => entries[:]).unwrap_or([]),
        first_entry,
        source_completed_at,
        completed,
        (retained, working) => {
          guard @execution.execution_capacity(retained, working) is Some(extent) else {
            return false
          }
          @local.reserve_effect_unit_publication_capacity(
            run,
            self._retained_plan,
            first.request,
            extent,
          )
          is Ok(_)
        },
      ) {
      Ok(value) => value
      Err(issue) =>
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalOriginalLookupSourceEvidenceUnavailable", issue,
        )
    }
  })
  match
    access.save_source_receipt(
      live,
      decisions,
      { entry: receipt_start, capture: Some(capture), },
      store,
    ) {
    Ok(_) => ()
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Authority(issue)
  }
}

///|
// Acquire one loan before the first physical lookup. The Raw response and
// Model paths require the same claimed, uncancelled Run and exact Store.
// Per-request authorization and activation still precede each Source read.
fn NativeClientMockModelWork::lookup_raw_key_in_original_read(
  self : Self,
  store : @publication_store.Store,
  start : NativeValuesWorkStart,
) -> Result[Bytes, NativeClientMockModelIssue] {
  guard !self.closed &&
    !self.closing &&
    self.capture.opening is JournalAcquired(host) &&
    physical_equal(start.journal(), host.journal) &&
    @host.client_request_identity_relation(start.request(), self.request)
    is SameRequest else {
    return Err(ForeignOriginal)
  }
  if self.original_model_store() is Some(expected) &&
    !physical_equal(store, expected) {
    return Err(ForeignOriginal)
  }
  let (bytes, nodes, depth) = native_private_evidence_read_codec_limits
  match
    self.capture.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      additional=Some((32, 1, 1)),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  let (authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  let binding = match
    installed_publication_binding(self.namespace_id, authority, device, inode) {
    Ok(value) => value
    Err(issue) => return Err(Original(Journal(issue)))
  }
  self.capture
  .with_current_adoption_material_in_original_read((host, _, access) => {
    native_model_raw_run_current(
      host,
      self.request,
      self.definition,
      binding,
      access.reads,
    ).bind(_ => native_content_evidence_key(host, access.reads))
  })
  .map_err(issue => Original(issue))
}

///|
/// An approved prefix lends the already signed holdings. All physical
/// originals are read under the same Run; no File or Model is opened here.
fn[ScopeIssue] NativeLocalFileEffectWork::restore_model_content(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  recovery : NativeEffectModelResume,
  connection : String,
  item : NativeModelLookupOccurrence,
  lookup : @host.ClientKeyedLookupInput,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  resource : @values.ReferenceIssuer,
  completed : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let request = self.first.request
  guard physical_equal(
      @host.client_keyed_lookup_acquisition(lookup),
      item.keyed,
    ) &&
    @strategy_view.checked_source_occurrence_address(
      @host.client_keyed_acquisition_check(item.keyed),
    )
    is Some(@strategy_view.LookupInput(..) as address) &&
    recovery.source_captures().observe_source(address)
    is Ok(SavedSourceBody(saved)) &&
    recovery.matches_work(work) &&
    physical_equal(work.capture, journal) &&
    @publication.publication_contract_identity(work.definition) ==
    @publication.publication_contract_identity(self.first.definition) &&
    store.custody_location() is Ok((authority, _, _)) &&
    authority == installation.store_authority_cid else {
    refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
  }
  let original : NativeSavedLookupReceipt = {
    lookup,
    request,
    definition: work.definition,
    max_depth: work._retained_limits.identity.wire.max_depth,
    store,
    namespace_id: installation.namespace_id,
    authority,
    receipt: saved,
    direct_completed: completed,
    clock: ports.clock,
  }
  original.restore(
    receive => {
      ports.with_request(journal, () => {
        receive() catch {
          issue => raise_native_effect_lookup_restore(issue)
        }
      })
    },
    (snapshot, limits) => {
      work.read_model_lookup_pages(connection, snapshot, limits)
    },
    () => self.read_lifetime.is_live() && (ports.execution_current)(),
    resource,
    quote => {
      @local.reserve_effect_unit_publication_capacity(
        run,
        self._retained_plan,
        request,
        quote,
      )
      is Ok(_)
    },
    close => self.acquisition.site_returns.push(close),
  ) catch {
    issue => raise_native_effect_lookup_restore(issue)
  }
}

///|
fn[T] raise_native_effect_lookup_restore(issue : Error) -> T raise Error {
  match issue {
    NativeSavedLookupRefusal::LookupBinding =>
      refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
    NativeSavedLookupRefusal::LookupCapacity =>
      refuse_model_effect_content("LocalOriginalModelKeyedCapacityUnavailable")
    NativeSavedLookupRefusal::LookupMetadata(_) =>
      refuse_model_effect_content(
        "LocalOriginalLookupSourceEvidenceUnavailable",
      )
    NativeSavedLookupRefusal::LookupJournal(issue) =>
      raise NativeLocalFileEffectContentIssue::Model(
        "LocalOriginalLookupSourceEvidenceUnavailable",
        Original(issue),
      )
    NativeSavedLookupRefusal::LookupAssembly(_) =>
      refuse_model_effect_content("LocalOriginalContentAssemblyUnavailable")
    original => raise original
  }
}

///|
/// Borrow Content already held by the authenticated Lookup page. The caller's
/// original Read supplies the capacity and keeps the exact custody return.
fn native_recovered_lookup_content_issuer(
  store : @publication_store.Store,
  definition : @publication.PublicationContract,
  namespace_id : String,
  authority : String,
  scope : String,
  limits : @execution.RetainedRowDecodeLimits,
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity) -> Bool,
  retain : (() -> Bool) -> Unit,
) -> @values.ReferenceIssuer {
  @values.bind_reference_issuer(
    (contract, wire) => {
      guard current() &&
        contract.shape is @value_contract.ContentRef(..) &&
        @host.prepare_recovered_client_effect_command_capture(
          definition,
          namespace_id,
          authority,
          scope,
          wire,
          {
            max_bytes: limits.max_bytes,
            max_nodes: limits.max_nodes,
            max_depth: limits.max_depth,
            max_text_units: limits.max_text_bytes,
          },
        )
        is Ok(Some((saved, holding))) &&
        store.captured_content_custody_construction_inventory(
          terminal_content_read_bytes,
          candidate=Some(saved),
        )
        is Some(layout) &&
        @execution.preparation_representation_cost(layout) is Some(bytes) &&
        @execution.execution_capacity(bytes, bytes) is Some(quote) &&
        fund(quote) &&
        store.prepare_captured_content_custody(saved, holding) is Ok(custody) else {
        return false
      }
      retain(() => custody.retry_cleanup() is Ok(true))
      custody.restore() is Ok(_) &&
      current() &&
      custody.confirm(terminal_content_read_bytes) is Ok(_) &&
      current()
    },
    _ => current(),
  )
}

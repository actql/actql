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
type NativeModelKeyedCapture = async (
  @strategy.CapturedEffectRunDAG,
  Int32,
  NativeModelLookupOccurrence,
  @strategy.CapturedManagedRelationRead,
) -> Unit raise Error

///|
/// Capture checked keyed Content for the accepted Model using its original File
/// sources and Store. Each durable activation and page belongs to that Work.
fn[ScopeIssue] NativeLocalFileEffectWork::model_content_capture(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  scopes : Array[@host.ClientModelReadScope],
  work : NativeClientMockModelWork,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  record_bytes : Int32,
  files : Array[LocalProjectMockFileSource]?,
  live : (
    NativeLocalRelationOriginalAccess,
    NativeLocalStoreOperation,
    NativeLocalRunPolicyBinding,
    NativeClientWorkFirstStart,
  )?,
  connection : String,
  adoption_cid : String,
  completed : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> NativeModelKeyedCapture? raise Error {
  guard self.model_lookups.is_empty() &&
    effect_model_lookup_material(self.first.materials) is Ok(items) else {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  }
  if items.is_empty() {
    return None
  }
  self.model_lookups = items
  for item in items {
    self.lookup_holdings.push(item.holding)
  }
  Some(async fn(host, offset, item, borrow_managed) raise Error {
    guard items.get(offset) is Some(selected) &&
      physical_equal(selected, item) &&
      scopes.get(item.model) is Some(scope) &&
      self.first._retained_models.get(item.model) is Some(original) &&
      physical_equal(original.graph, item.graph) &&
      item.holding.val is None else {
      refuse_model_effect_content("LocalOriginalModelContentUnavailable")
    }
    let start = work.lookup_entries
      .map(entries => entries.length())
      .unwrap_or(0)
    self.capture_model_content_in_original_read(
      journal, run, scope, host, item, offset, work, store, installation, record_bytes,
      files, live, connection, adoption_cid, completed, ports, borrow_managed,
    )
    if work.lookup_entries is Some(entries) {
      item.entries = Some((work, start, entries.length()))
    }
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
  item : NativeModelLookupOccurrence,
  offset : Int32,
  work : NativeClientMockModelWork,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  record_bytes : Int32,
  selected_files : Array[LocalProjectMockFileSource]?,
  live : (
    NativeLocalRelationOriginalAccess,
    NativeLocalStoreOperation,
    NativeLocalRunPolicyBinding,
    NativeClientWorkFirstStart,
  )?,
  connection : String,
  adoption_cid : String,
  source_completed_at : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  borrow_managed : @strategy.CapturedManagedRelationRead,
) -> Unit raise Error {
  let keyed = item.keyed
  let first = self.first
  let limits = first._retained_models[item.model]._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  })
  guard @host.client_infer_occurrence_keyed_source_identity(
      item.graph.occurrence,
    )
    is Some((content_ref, cid)) &&
    @host.client_infer_plan_native_keyed_read_profile(item.graph)
    is Some(profile) else {
    refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
  }
  let restored = self.acquisition.restored_queries
  let inputs = if restored.is_empty() {
    self.acquisition.captured_inputs
  } else {
    restored.map(saved => {
      @local.accounted_client_source_capture_input(saved.capture).unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
        },
      )
    })
  }
  let left = ports.with_request(journal, () => {
    @local.prepare_installed_original_composed_keyed_host_input_left(
      run,
      scope,
      compiled,
      first.definition,
      item.graph,
      keyed,
      inputs,
      host,
      limits.input.rows.operation_entries,
      limits.identity.wire.max_bytes,
      Some(borrow_managed),
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalModelKeyedLeftUnavailable")
    })
  })
  let authorize = (
    source : LocalProjectMockSourceDeclaration,
    view : @rows.RowDeclaredView,
  ) => {
    match
      work.require_source_in_original_read(
        connection,
        source._retained_connection,
        view.resource,
      ) {
      Ok(_) => ()
      Err(issue) =>
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalSourceAuthorizationUnavailable", issue,
        )
    }
  }
  let (lookup, rows, binding_wire, response_bytes) = ports.with_request(
    journal,
    () => {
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
        refuse_model_effect_content(
          "LocalOriginalModelKeyedCapacityUnavailable",
        )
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
      match
        @host.prepare_client_keyed_native_left_identity(
          lookup,
          limits.identity.rows,
          limits.output_values,
          limits.identity.wire,
          limits.identity.logical_wire,
          limits.identity.schema,
          limits.identity.work,
          limits.identity.workspace,
        ) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectContentIssue::Source(
            "LocalOriginalLookupLeftIdentityUnavailable",
            @row_file.Lookup(issue),
          )
      }
      for index, input in inputs {
        let (original, captured) = if restored.get(index) is Some(saved) {
          guard saved.matches_plan(self._retained_plan, index) &&
            saved.completed == source_completed_at else {
            refuse_model_effect_content(
              "LocalOriginalLookupSourceEvidenceUnavailable",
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
        } else {
          guard self.acquisition.input_originals.get(index) is Some(original) else {
            refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
          }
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
                ) => {
                  origin
                  .query_publication_evidence(
                    identity, logical, authority, policy, at,
                  )
                  .to_option()
                }),
              )
            WholeEffectInput(source, acquisition) => {
              guard @rows.row_captured_input_live_capture(input)
                is Some(capture) else {
                refuse_model_effect_content(
                  "LocalOriginalSourceCaptureUnavailable",
                )
              }
              (@host.Whole(source), @host.LiveWhole(capture, acquisition))
            }
            QueryEffectInput(acquisition, _) => {
              guard @rows.row_captured_input_live_capture(input)
                is Some(capture) else {
                refuse_model_effect_content(
                  "LocalOriginalSourceCaptureUnavailable",
                )
              }
              (
                @host.Query(@rows.row_acquisition_requirement(acquisition)),
                @host.LiveQuery(capture, acquisition),
              )
            }
          }
        }
        match
          @host.prepare_client_keyed_native_source_evidence(
            lookup,
            index,
            original,
            captured,
            first.request,
            installation.retention,
            source_completed_at,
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
          Ok(_) => ()
          Err(issue) =>
            raise NativeLocalFileEffectContentIssue::Source(
              "LocalOriginalLookupSourceEvidenceUnavailable",
              @row_file.Lookup(issue),
            )
        }
      }
      match
        @host.prepare_client_keyed_native_left_relation(
          lookup,
          first.request,
          installation.retention,
          adoption_cid,
          record_bytes,
          limits.identity.wire.max_nodes,
          limits.identity.wire.max_depth,
        ) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectContentIssue::Source(
            "LocalOriginalLookupLeftArtifactUnavailable",
            @row_file.Lookup(issue),
          )
      }
      (
        lookup,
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
    },
  )
  ports.with_request(journal, () => {
    let profile = @host.client_infer_plan_native_keyed_read_profile(item.graph).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
      },
    )
    @host.start_client_keyed_lookup_request_plan(
      lookup,
      native_read_profile=Some(profile),
      native_start=if restored.is_empty() {
        Some(((ports.clock)(), native_file_monotonic_now(), adoption_cid))
      } else {
        None
      },
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    })
  })
  for row in 0..<rows {
    ports.with_request(journal, () => {
      retain_native_model_lookup_request(lookup, row).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalModelKeyedRequestUnavailable")
      })
    })
  }
  ports.with_request(journal, () => {
    @host.finish_client_keyed_lookup_request_plan(lookup, 16384, 1024, 20).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
      },
    )
    |> ignore
    @host.prepare_client_keyed_native_batch_plan(lookup, 16384, 1024, 20).unwrap_or_else(() => {
        refuse_model_effect_content(
          "LocalOriginalModelKeyedBatchPlanUnavailable",
        )
      },
    )
    |> ignore
  })
  if !restored.is_empty() {
    guard work.claimed_model_resume() is Some(claim) &&
      self.acquisition.recovery is Some((origins, inputs)) &&
      origins.content_origin(content_ref, cid) is Some(original) &&
      @rows.row_declaration_view(original.declaration, content_ref)
      is Some(content) &&
      @publication.publication_contract_json(profile) ==
      @publication.publication_contract_json(original.profile) &&
      original.physical_source() is Some(physical) else {
      refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    }
    let declaration = original.declaration
    let current = () => {
      self.read_lifetime.is_live() && (ports.execution_current)()
    }
    let mut issuer = None
    for index, (source, _) in inputs.ordered {
      let (bound, account) = match source {
        DeclaredFile(file) =>
          (
            file._retained_profile.declaration,
            file._retained_source._retained_connection,
          )
        SiteRows(site) => (site.profile.declaration, site.profile.connection)
        ResidentQuery(_) => continue
      }
      if !physical_equal(bound, declaration) {
        continue
      }
      guard @local.prepared_installed_effect_managed_whole_source(
          self._retained_plan,
          index,
        )
        is Ok((_, _, capacity)) else {
        continue
      }
      let acquisition = @local.installed_whole_source_acquisition(capacity)
      if !@rows.row_input_acquisition_is_listing(acquisition) {
        continue
      }
      let facts = @rows.row_input_acquisition_facts(acquisition)
      guard @rows.row_declaration_view(declaration, facts.source_ref)
        is Some(listing) &&
        original.matches_listing(facts.source_ref, facts.source_contract_cid) &&
        origins.reference_issuer(declaration, capacity, first.request, current)
        is Some(resource) else {
        refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
      }
      let check = fn() raise Error {
        for view in [listing, content] {
          if work.require_source_in_original_read(
              connection,
              account,
              view.resource,
            )
            is Err(issue) {
            raise NativeLocalFileEffectContentIssue::Model(
              "LocalSourceAuthorizationUnavailable", issue,
            )
          }
        }
      }
      check()
      issuer = Some((resource, check))
    }
    guard issuer is Some((resource, check)) else {
      refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
    }
    item.physical = Some(physical)
    self.restore_model_content(
      journal, run, work, claim, connection, offset, lookup, store, installation,
      resource, source_completed_at, ports,
    )
    check()
    return
  }
  let origins : NativeLocalListingOrigins = {
    project: None,
    declared: selected_files,
  }
  let selected = origins.content_origin(content_ref, cid)
  if selected is Some(original) {
    guard item.physical is None &&
      physical_equal(original.profile, profile) &&
      original.physical_source() is Some(physical) else {
      refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    }
    item.physical = Some(physical)
  }
  let site_plan = if self.acquisition.registered_site
    is Some({ site: Some(sites), .. }) {
    match sites.checked_view(content_ref, cid) {
      Ok(None) => None
      Ok(Some({ port: Some(site), profile: source, .. })) => {
        guard item.physical is None &&
          @rows.row_declaration_file_read_physical_source(
            source.declaration,
            profile,
          )
          is Some(original) &&
          select_native_local_site_keyed_plan(site, keyed) is Ok(plan) &&
          physical_equal(plan.declaration, source.declaration) else {
          refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
        }
        item.physical = Some(original)
        Some(plan)
      }
      _ => refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    }
  } else {
    None
  }
  guard item.physical is Some(_) else {
    refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
  }
  let live_site = if site_plan is Some(site) && rows > 0 {
    guard live is Some((access, operation, policy, start)) &&
      @local.installed_effect_source_acquisition_ledger(
        run,
        self._retained_prepared,
        first.request,
      )
      is Ok(ledger) else {
      refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
    }
    let original = self.open_original_keyed_site(
      site,
      journal,
      operation,
      policy,
      store,
      start,
      access,
      () => self.read_lifetime.is_live() && (ports.owner_current)(),
    )
    let reads = inputs.map(input => {
      @rows.row_captured_input_live_capture(input).bind(
        @rows.row_capture_original_read,
      )
    })
    let sources = inputs.filter_map(@rows.row_captured_input_source)
    guard sources.length() == inputs.length() &&
      reads.length() == inputs.length() else {
      refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
    }
    Some((site, original, operation, start, ledger, reads, sources))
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
    let key = match work.lookup_raw_key_in_original_read(store) {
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
      guard selected is Some({ declared: Some((file, binding)), .. }) &&
        (file._retained_resolve_identity)(binding, reference) is Some(_) else {
        refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
      }
      (request, Some((file, binding)))
    })
    if selected_file is Some((file, binding)) {
      authorize(file._retained_original, binding.content)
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
      match work.persist_lookup_activation_for_graph(activation, item.graph) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectContentIssue::Model(
            "LocalOriginalLookupActivationUnavailable", issue,
          )
      }
    }
    let response = if live_site
      is Some((site, access, operation, start, ledger, reads, sources)) {
      let { publisher, stopped, current, http, .. } = access
      let retain = close => self.acquisition.site_returns.push(close)
      let raw : NativeLocalLookupResponseOriginal = {
        work,
        request,
        retention: installation.retention,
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
          start.definition_cid,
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
        match raw.prepare_page(captured, record_bytes) {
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
        .bind_lookup_raw_retention(installation.retention, protection.unwrap())
        .unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalRawRetentionUnavailable")
        })
        content
      })
      activate()
      let mut complete = false
      while !complete {
        authorize(file._retained_original, binding.content)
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
        work.persist_original_lookup_page(page, () => {
          content.keyed_captured_page_matches(
            page,
            work.request,
            work.compiled,
            work.definition,
            item.graph,
          )
        }) {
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
    if live_site is Some((_, access, _, _, _, _, _)) {
      guard @host.bind_client_keyed_response_read(
        keyed,
        lookup,
        access.with_response_read,
      ) else {
        refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
      }
    }
    @host.finish_client_keyed_lookup_publication_input(
      lookup,
      16384,
      1024,
      20,
      retain_body=true,
      native_completion=Some(((ports.clock)(), native_file_monotonic_now())),
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalContentAssemblyUnavailable")
    })
    |> ignore
  })
}

///|
// Acquire one loan before the first physical lookup. The Raw response and
// Model paths require the same claimed, uncancelled Run and exact Store.
// Per-request authorization and activation still precede each Source read.
fn NativeClientMockModelWork::lookup_raw_key_in_original_read(
  self : Self,
  store : @publication_store.Store,
) -> Result[Bytes, NativeClientMockModelIssue] {
  guard !self.closed && !self.closing && self.first_start is Some(_) else {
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
  claim : NativeClaimedModelResume,
  connection : String,
  offset : Int32,
  lookup : @host.ClientKeyedLookupInput,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  resource : @values.ReferenceIssuer,
  completed : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let request = self.first.request
  let definition = self.first.definition
  let scope = @host.client_request_authority_scope_cid(request)
  let index = self.acquisition.restored_queries.length() + offset
  let bodies = claim.source_captures()
  let limit = @publication.SourceCapture.limit()
  let depth = work._retained_limits.identity.wire.max_depth
  let limits : @execution.RetainedRowDecodeLimits = {
    max_bytes: limit,
    max_nodes: limit,
    max_text_bytes: limit,
    max_depth: depth,
  }
  guard bodies.length() ==
    self.acquisition.restored_queries.length() + self.model_lookups.length() &&
    bodies[index].length() <= limit &&
    physical_equal(work.capture, journal) &&
    store.custody_location() is Ok((authority, _, _)) &&
    authority == installation.store_authority_cid else {
    refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
  }
  let current = () => {
    self.read_lifetime.is_live() && (ports.execution_current)()
  }
  let fund = (bytes, nodes, height) => {
    @local.model_recovery_snapshot_capacity(bytes, nodes, height) is Some(quote) &&
    @local.reserve_effect_unit_publication_capacity(
      run,
      self._retained_plan,
      request,
      quote,
    )
    is Ok(_)
  }
  let snapshot = ports.with_request(journal, () => {
    guard fund(bodies[index].length(), 1, 1) else {
      refuse_model_effect_content("LocalOriginalModelKeyedCapacityUnavailable")
    }
    let wire = @utf8.decode(bodies[index]) catch {
      _ => refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
    }
    @host.prepare_client_model_lookup_reconstruction(
      lookup,
      claim.selected.run_definition_cid() + "/" + index.to_string(),
      wire,
      request,
      completed,
      (ports.clock)(),
      limits,
      current,
      fund,
    ).unwrap_or_else(() => {
      refuse_model_effect_content(
        "LocalOriginalLookupSourceEvidenceUnavailable",
      )
    })
  })
  let pages = match work.read_model_lookup_pages(connection, snapshot, limits) {
    Ok(value) => value
    Err(issue) =>
      raise NativeLocalFileEffectContentIssue::Model(
        "LocalOriginalLookupSourceEvidenceUnavailable",
        Original(issue),
      )
  }
  ports.with_request(journal, () => {
    let content = native_recovered_lookup_content_issuer(
      store,
      definition,
      installation.namespace_id,
      authority,
      scope,
      limits,
      current,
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
    )
    @host.restore_client_model_lookup_capture(
      snapshot,
      pages,
      limits,
      @values.bind_reference_domains(resource, content),
      current,
      fund,
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalContentAssemblyUnavailable")
    })
  })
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

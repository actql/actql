///|
// The original lookup borrows successful captures until assembly retires.
// A partially constructed physical reader and an unacknowledged Journal
// operation also remain with this command for its first close.
priv struct LocalProjectFileLookupContent {
  captures : Array[@row_file.NativeRelationFileCapture]
  first : @local_host.NativeClientWorkFirstStart
  mut pending_read : @local_values.ClientInstalledKeyedSourceRead?
  mut failure : @row_file.NativeRelationFileFailure?
  mut journal : @local_host.NativeLocalEffectLookupActivation?
  mut suffix_entered : Bool
  mut suffix : @local_values.LocalValuesExecution?
  mut suffix_failure : @local_values.LocalValuesExecutionFailure?
  mut publication : LocalProjectFileKeyedPublication?
  mut effect_inputs : @strategy.CapturedEffectInputs?
  mut result_capture : @local_values.ClientInstalledEffectOperationBorrow?
  result_exports : Array[LocalProjectFileResultExport]
  mut _retained_public_results : LocalProjectFilePublicResultSet?
  mut preview : LocalProjectFileEffectPreview?
  mut review : @local_host.NativeMockEffectReview?
  proposals : Array[LocalProjectFileEffectProposal]
}

///|
fn LocalCommandPreparationOriginal::require_project_file_content_capacity(
  self : Self,
  construction : LocalProjectFileListingConstruction,
  retained : Int64,
  peak : Int64,
) -> Unit raise ClientStop {
  if !construction.fund(retained, peak, reusable=false) {
    if construction.refusal is Some(issue) {
      self.retain_primary(CommandSavedFileResource(issue))
    }
    stop("LocalOriginalFileContentCapacityUnavailable")
  }
}

///|
fn[T] LocalCommandPreparationOriginal::project_file_content_result(
  self : Self,
  result : Result[T, @row_file.NativeRelationFileIssue],
  stage : String,
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessSource(issue))
      stop(stage)
    }
  }
}

///|
fn LocalCommandBusinessPreparation::capture_project_file_content(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  prepared : @run_host.PreparedClientEffectComputation,
  run : @local_values.ClientRequestEffectKeyedRun,
  keyed : @run_host.ClientKeyedAcquisition,
  lookup : @run_host.ClientKeyedLookupInput,
  projection : LocalProjectFileSourceProjection,
  listing : @row_file.NativeDirectoryListingSource,
  first : @local_host.NativeClientWorkFirstStart,
  installation : LocalRunInstallation,
  record_nodes : Int,
  record_depth : Int,
  current : () -> Bool,
  authorize : (String) -> Unit raise ClientStop,
) -> Unit raise ClientStop {
  guard self.original.host is Some(host) &&
    self.original.business is Some(business) &&
    business.execution is Some(execution) &&
    business.store is Some(store) &&
    business.project_file_construction is Some(construction) &&
    projection.lookup is Some(saved) &&
    physical_equal(saved, lookup) &&
    projection.lookup_content is None &&
    installation.record_wire_bytes() is Some(record_bytes) &&
    @run_host.client_keyed_acquisition_source_evidence_facts(keyed)
    is Some(facts) &&
    @row_host.row_declaration_view(projection.declaration, facts.source_ref)
    is Some(view) &&
    view.resource == "contents" else {
    stop("LocalOriginalFileContentUnavailable")
  }
  let (limits, row_limits, page_limits, reference_limits) = self.original.with_business_request(
    self.capture,
    () => {
      // Back the Host limit records, their nested page/row/schema controls
      // and the returned tuple in the same managed execution.
      let controls = @execution.preparation_representation_cost({
        record_headers: 14L,
        reference_slots: 16L,
        scalar_words: 51L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }).unwrap()
      self.original.require_project_file_content_capacity(
        construction, controls, controls,
      )
      let transport = local_project_mock_file_limits()
      let response_limit = @compiler_environment.lookup_capacity_response_bytes_per_page(
        @sourceviews.keyed_source_capacity(
          @run_host.client_keyed_acquisition_facts(keyed),
        ),
      )
      guard response_limit > 0L &&
        response_limit <= transport.page.max_bytes.to_int64() else {
        stop("LocalOriginalFileContentCapacityUnavailable")
      }
      let limits : @row_file.NativeRelationFileLimits = {
        ..transport,
        page: {
          ..transport.page,
          max_bytes: response_limit.to_int(),
          max_rows: 1,
        },
        diagnostic_ceiling: self.original.profile.diagnostic_ceiling,
      }
      let page = limits.page
      let value_limits : @execution.ValueLimits = {
        max_nodes: page.max_nodes,
        max_text_bytes: page.max_bytes,
        max_depth: page.max_depth,
        max_work: limits.max_work,
      }
      let wire_limits : @execution.RowWireLimits = {
        max_columns: view.fields.length(),
        max_bytes: page.max_bytes,
        max_nodes: page.max_nodes,
        max_depth: page.max_depth,
        max_order_work: limits.max_work,
      }
      let row_limits : @row_host.RowKeyedLimits = {
        page,
        retention: value_limits,
        request: {
          max_work: limits.max_work,
          max_pairs: page.max_nodes,
          values: {
            max_nodes: page.max_nodes,
            max_depth: page.max_depth,
            max_text_bytes: page.max_bytes,
          },
        },
        wire: wire_limits,
      }
      let schema : @execution.RelationSchemaIdentityLimits = {
        max_fields: wire_limits.max_columns,
        max_bytes: page.max_bytes,
        max_nodes: page.max_nodes,
        max_depth: page.max_depth,
      }
      let page_limits : @run_host.PublicationOutputExportLimits = {
        max_result_fields: wire_limits.max_columns,
        max_result_mapping_work: limits.max_work,
        max_result_order_work: wire_limits.max_order_work,
        max_result_workspace_entries: limits.max_work,
        max_rows: 1,
        values: value_limits,
        payload_wire: wire_limits,
        logical_wire: wire_limits,
        schema,
        max_batch_bytes: page.max_bytes,
      }
      let reference_limits : @admitted.ReferenceLimits = {
        max_bytes: transport.page.max_bytes,
        max_nodes: page.max_nodes,
        max_depth: page.max_depth,
        max_text_units: transport.page.max_bytes,
      }
      (limits, row_limits, page_limits, reference_limits)
    },
  )
  let (content, parent, binding) = self.original.with_business_request(
    self.capture,
    () => {
      let parent = command_preparation_result(
        @local_values.installed_effect_keyed_original(
          managed,
          prepared,
          run.request,
        ).map_err(issue => CommandBusinessEffectProposals(Managed(issue))),
        stage=Some("project-file-content-parent"),
      )
      // One persistent binding is shared by all original children. Its closed
      // codec fields and the original Run Definition parser overlap once here.
      let definition_units = @publication.publication_contract_json(
          run.definition,
        )
        .length()
        .to_int64()
      guard @execution.checked_preparation_add_product(
          8192L, definition_units, 6L,
        )
        is Some(bound) &&
        bound <= 2147483647L &&
        @run_host.client_protocol_metadata_construction_bytes(
          bound.to_int(),
          32L,
          copies=3,
        )
        is Some((peak, controls)) &&
        @execution.preparation_representation_cost({
          // Include the pending managed Read slot and its live Some holder.
          record_headers: 14L,
          reference_slots: 67L,
          scalar_words: 13L,
          owned_utf16_units: 8192L,
          owned_wire_bytes: 0L,
        })
        is Some(retained) else {
        stop("LocalOriginalFileContentCapacityUnavailable")
      }
      self.original.require_project_file_content_capacity(
        construction,
        retained,
        Int64::max(retained, peak + controls),
      )
      let state : LocalProjectFileLookupContent = {
        captures: [],
        first,
        pending_read: None,
        failure: None,
        journal: None,
        suffix_entered: false,
        suffix: None,
        suffix_failure: None,
        publication: None,
        effect_inputs: None,
        result_capture: None,
        result_exports: [],
        _retained_public_results: None,
        preview: None,
        review: None,
        proposals: [],
      }
      projection.lookup_content = Some(state)
      let binding = native_effect_content_binding(
        installation,
        run.request,
        run.definition,
        keyed,
      )
      guard binding.length() <= 8192 else {
        stop("LocalOriginalContentBindingUnavailable")
      }
      (state, parent, binding)
    },
  )
  while true {
    let selected = self.original.with_business_request(self.capture, () => {
      match @run_host.client_keyed_lookup_next_planned_row(lookup) {
        None => None
        Some(row) => {
          let request = self.original.project_file_content_result(
            @run_host.client_keyed_lookup_planned_request(lookup, row).map_err(issue => {
              @row_file.Lookup(issue)
            }),
            "LocalOriginalFileContentRequestUnavailable",
          )
          Some(request)
        }
      }
    })
    guard selected is Some(request) else { break }
    authorize("contents")
    let cached = self.original.with_business_request(self.capture, () => {
      self.original.project_file_content_result(
        @run_host.find_client_keyed_lookup_response(lookup, request).map_err(issue => {
          @row_file.Lookup(issue)
        }),
        "LocalOriginalContentCacheUnavailable",
      )
    })
    if cached >= 0 {
      self.original.with_business_request(self.capture, () => {
        self.original.project_file_content_result(
          @run_host.reuse_client_keyed_lookup_response(lookup, request, cached).map_err(issue => {
              @row_file.Lookup(issue)
            },
          ),
          "LocalOriginalContentCacheUnavailable",
        )
      })
    } else {
      let (source, activation) = self.original.with_business_request(
        self.capture,
        () => {
          let previous = content.captures.length().to_int64()
          guard @execution.preparation_array_representation(1L, previous, false).bind(
              @execution.preparation_representation_cost,
            )
            is Some(before) &&
            @execution.preparation_array_representation(
              1L,
              previous + 1L,
              false,
            ).bind(@execution.preparation_representation_cost)
            is Some(after) &&
            @execution.preparation_array_representation(1L, previous + 1L, true).bind(
              @execution.preparation_representation_cost,
            )
            is Some(append) &&
            @execution.preparation_representation_cost({
              record_headers: 12L,
              reference_slots: 38L,
              scalar_words: 16L,
              owned_utf16_units: 0L,
              owned_wire_bytes: 0L,
            })
            is Some(frame) else {
            stop("LocalOriginalFileContentCapacityUnavailable")
          }
          self.original.require_project_file_content_capacity(
            construction,
            after - before,
            append - before + frame,
          )
          guard content.pending_read is None else {
            stop("LocalOriginalFileContentReadUnavailable")
          }
          let read = self.original.project_file_content_result(
            @local_values.begin_installed_managed_effect_keyed_source_read(
              managed,
              keyed,
              request,
              projection.declaration,
              row_limits,
            ).map_err(issue => @row_file.ManagedRead(issue)),
            "LocalOriginalFileContentReadUnavailable",
          )
          // The managed child may exist before a capture owner does. Retain
          // it before any fallible input or capture preparation.
          content.pending_read = Some(read)
          let acquisition = @local_values.installed_keyed_source_read_acquisition(
            read,
          ).unwrap_or_else(() => stop("LocalOriginalFileContentReadUnavailable"))
          let input = self.original.project_file_content_result(
            @row_file.prepare_native_listed_file_content_input(
              run.compiled,
              run.definition,
              keyed,
              request,
              store,
              binding,
              reference_limits,
              limits.page.max_bytes,
              local_status_watch_now_ffi,
              local_utc_now,
            ),
            "LocalOriginalContentInputUnavailable",
          )
          let source = match
            @row_file.prepare_native_managed_listed_file_keyed_capture(
              host,
              execution,
              projection.declaration,
              view.source_ref,
              read,
              acquisition,
              listing,
              projection.issuer,
              "native-project-content",
              limits,
              input,
            ) {
            Ok(original) => {
              content.captures.push(original)
              content.pending_read = None
              original
            }
            Err(failure) => {
              content.failure = Some(failure)
              self.original.retain_primary(
                CommandBusinessSource(failure.issue()),
              )
              stop("LocalOriginalContentCaptureUnavailable")
            }
          }
          self.original.project_file_content_result(
            source.bind_lookup_raw_retention(installation.retention),
            "LocalOriginalRawRetentionUnavailable",
          )
          let activation = self.original.project_file_content_result(
            @run_host.prepare_client_keyed_native_activation(
              lookup,
              request,
              run.request,
              self.host.adoption_cid(),
              local_utc_now(),
              local_status_watch_now_ffi(),
              record_bytes,
              record_nodes,
              record_depth,
            ).map_err(issue => @row_file.Lookup(issue)),
            "LocalOriginalLookupActivationUnavailable",
          )
          (source, activation)
        },
      )
      let journal = match
        self.capture.prepare_effect_lookup_activation(
          first,
          parent,
          run.request,
          run.definition,
          projection.declaration,
          activation,
        ) {
        Ok(original) => {
          content.journal = Some(original)
          original
        }
        Err(issue) => {
          self.original.retain_primary(CommandAdoption(issue))
          stop("LocalOriginalLookupActivationUnavailable")
        }
      }
      match
        journal.persist_in_original_read(
          self.principal,
          self.connection,
          local_utc_now,
          current,
        ) {
        Ok(_) => ()
        Err(issue) => {
          self.original.retain_primary(CommandAdoption(issue))
          stop("LocalOriginalLookupActivationUnavailable")
        }
      }
      // The physical file is opened by advance, after the same Journal
      // acknowledged activation and the original Source grant is checked.
      let mut completed = false
      while !completed {
        authorize("contents")
        completed = self.original.with_business_request(self.capture, () => {
          match source.advance(31) {
            Ok(done) => done
            Err(failure) => {
              self.original.retain_primary(
                CommandBusinessSource(failure.issue()),
              )
              stop("LocalOriginalContentAdvanceUnavailable")
            }
          }
        })
      }
      let prepared_page = self.original.with_business_request(self.capture, () => {
        match
          source.prepare_listed_keyed_page_original(
            page_limits,
            limits.max_work,
            record_bytes,
            record_nodes,
            record_depth,
          ) {
          Ok(value) => value
          Err(failure) => {
            self.original.retain_primary(CommandBusinessSource(failure.issue()))
            stop("LocalOriginalLookupPageUnavailable")
          }
        }
      })
      match
        journal.persist_page_in_original_read(
          source,
          prepared_page,
          self.principal,
          self.connection,
          local_utc_now,
          current,
        ) {
        Ok(_) => ()
        Err(issue) => {
          self.original.retain_primary(CommandAdoption(issue))
          stop("LocalOriginalLookupPageAdoptionUnavailable")
        }
      }
      authorize("contents")
      self.original.with_business_request(self.capture, () => {
        guard content.journal is Some(original) &&
          physical_equal(original, journal) else {
          stop("LocalOriginalLookupPageAdoptionUnavailable")
        }
        let captured = self.original.project_file_content_result(
          journal.take_confirmed_page_capture(source, prepared_page),
          "LocalOriginalContentCaptureUnavailable",
        )
        self.original.project_file_content_result(
          @local_values.begin_client_original_keyed_lookup_response(
            keyed, lookup, request, captured,
          ).map_err(issue => {
            match issue {
              @local_values.Lookup(cause) => @row_file.Lookup(cause)
              @local_values.Acquisition(cause) => @row_file.Row(cause)
            }
          }),
          "LocalOriginalContentResponseUnavailable",
        )
      })
      content.journal = None
    }
    self.original.with_business_request(self.capture, () => {
      let mut copied = false
      while !copied {
        copied = self.original.project_file_content_result(
          @run_host.advance_client_keyed_lookup_input(lookup, 31).map_err(issue => {
            @row_file.Lookup(issue)
          }),
          "LocalOriginalContentAssemblyUnavailable",
        )
      }
    })
  }
  authorize("contents")
  self.original.with_business_request(self.capture, () => {
    self.original.project_file_content_result(
      @run_host.finish_client_keyed_lookup_publication_input(
        lookup,
        record_bytes,
        record_nodes,
        record_depth,
        retain_body=true,
        native_completion=Some((local_utc_now(), local_status_watch_now_ffi())),
      ).map_err(issue => @row_file.Lookup(issue)),
      "LocalOriginalContentAssemblyUnavailable",
    )
    |> ignore
  })
}

///|
// The current restored Run, checked Source and exact installed policy stay
// the operands for every held Content reference in this approved command.
priv struct LocalProjectFileSavedContentSource {
  compiled : @run_host.ClientCompiledRun
  definition : @publication.PublicationContract
  keyed : @run_host.ClientKeyedAcquisition
  binding : String
  limits : @admitted.ReferenceLimits
}

///|
// The parent retains this same child before the first Store read.
priv struct LocalProjectFileSavedContent {
  original : @publication.CapturedContentReference
  custody : @local_store.CapturedContentCustody
}

///|
fn LocalCommandPreparationOriginal::prepare_saved_project_file_content_source(
  self : Self,
  approval : @local_host.NativeLocalSavedEffectApprovalOriginal,
  request : @run_host.ClientRequestIdentity,
  installation : LocalRunInstallation,
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity?, Int64?) -> Bool,
) -> LocalProjectFileSavedContentSource raise ClientStop {
  let materials = approval.run_materials()
  let definition = materials.run_definition
  guard current() &&
    installation.record_wire_bytes() is Some(record_bytes) &&
    @scalar.admit_utf8_length(
      @publication.publication_contract_json(definition),
      record_bytes,
    )
    is Ok(bytes) &&
    @run_host.client_protocol_metadata_construction_bytes(
      Int::max(bytes, 8192),
      64L,
      copies=3,
    )
    is Some((codec, controls)) &&
    @execution.preparation_representation_cost({
      record_headers: 7L,
      reference_slots: 23L,
      scalar_words: 8L,
      owned_utf16_units: 8192L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(codec, controls, 1L).bind(working => {
      @execution.checked_preparation_add_product(retained, working, 1L)
    })
    is Some(peak) &&
    fund(
      @execution.execution_capacity(retained, peak),
      @local_host.native_saved_effect_constructor_placement(
        Int::max(bytes, 8192).to_int64(),
        64L,
      ),
    ) &&
    current() else {
    stop("LocalOriginalFileContentCapacityUnavailable")
  }
  let (compiled, keyed) = self.project_file_content_result(
    @run_host.client_stored_file_effect_content_source(materials, request).map_err(issue => {
        @row_file.Content(issue)
      },
    ),
    "LocalOriginalFileContentUnavailable",
  )
  let binding = native_effect_content_binding(
    installation, request, definition, keyed,
  )
  let page = local_project_mock_file_limits().page
  if binding.length() > 8192 || !current() {
    stop("LocalOriginalContentBindingUnavailable")
  }
  {
    compiled,
    definition,
    keyed,
    binding,
    limits: {
      max_bytes: page.max_bytes,
      max_nodes: page.max_nodes,
      max_depth: page.max_depth,
      max_text_units: page.max_bytes,
    },
  }
}

///|
// Recover the committed metadata of the same private holding. Byte and
// digest verification happens on its exact Reader during private staging.
fn LocalCommandPreparationOriginal::restore_saved_project_file_content(
  self : Self,
  source : LocalProjectFileSavedContentSource,
  request : LocalProjectFileSavedStoreRequest,
  store : @local_store.Store,
  chunk_bytes : Int,
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity?, Int64?) -> Bool,
  retain : (LocalProjectFileSavedContent) -> Unit,
) -> LocalProjectFileSavedContent raise ClientStop {
  let limits = source.limits
  guard current() &&
    @publication.effectful_publication_measurement_construction_inventory(
      limits.max_depth,
    ).bind(project_file_source_inventory_bytes)
    is Some(measurement) &&
    fund(
      @execution.execution_capacity(0L, measurement),
      @local_host.native_saved_effect_constructor_placement(
        0L,
        4L * limits.max_depth.to_int64(),
      ),
    ) &&
    current() else {
    stop("LocalOriginalFileContentCapacityUnavailable")
  }
  let (bytes, nodes, depth) = try {
    let measure = @encode.measuring_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    @canonical.emit_value(request.content, measure)
    @encode.finish_measurement_usage(measure)
  } catch {
    _ => stop("LocalOriginalFileContentUnavailable")
  }
  guard @run_host.client_protocol_metadata_construction_bytes(
      bytes,
      nodes.to_int64(),
      copies=4,
    )
    is Some((codec, controls)) &&
    @execution.preparation_representation_cost({
      record_headers: 8L,
      reference_slots: 20L,
      scalar_words: 6L,
      owned_utf16_units: bytes.to_int64() + 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(codec, controls, 1L).bind(working => {
      @execution.checked_preparation_add_product(retained, working, 1L)
    })
    is Some(peak) &&
    fund(
      @execution.execution_capacity(retained, peak),
      @local_host.native_saved_effect_constructor_placement(
        bytes.to_int64(),
        16L + 4L * nodes.to_int64(),
      ),
    ) &&
    current() else {
    stop("LocalOriginalFileContentCapacityUnavailable")
  }
  let wire = @canonical.stringify_value(request.content, bytes, nodes, depth) catch {
    _ => stop("LocalOriginalFileContentUnavailable")
  }
  let candidate = self.project_file_content_result(
    @run_host.prepare_client_stored_run_captured_content(
      source.compiled,
      source.definition,
      source.keyed,
      wire,
      source.binding,
      limits,
    ).map_err(issue => @row_file.Content(issue)),
    "LocalOriginalFileContentUnavailable",
  )
  let original = @run_host.client_captured_content_candidate(candidate)
  guard @run_host.client_captured_content_holding_cid(candidate)
    is Some(holding) &&
    store
    .captured_content_custody_construction_inventory(
      chunk_bytes,
      candidate=Some(original),
    )
    .bind(@execution.preparation_representation_cost)
    is Some(custody_bytes) &&
    fund(
      @execution.execution_capacity(custody_bytes, custody_bytes),
      @local_host.native_saved_effect_constructor_placement(
        chunk_bytes.to_int64(),
        64L,
      ),
    ) &&
    current() else {
    stop("LocalOriginalFileContentCapacityUnavailable")
  }
  let custody = match
    store.prepare_captured_content_custody(original, holding) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessStore(issue))
      stop("LocalOriginalFileContentUnavailable")
    }
  }
  let restored = { original, custody, }
  retain(restored)
  if !current() {
    stop("LocalOriginalFileContentUnavailable")
  }
  match custody.restore() {
    Ok(_) => ()
    Err(issue) => {
      self.retain_primary(CommandBusinessStore(issue))
      stop("LocalOriginalFileContentUnavailable")
    }
  }
  if !current() {
    stop("LocalOriginalFileContentUnavailable")
  }
  restored
}

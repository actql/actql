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
fn model_effect_content_binding(
  installation : @local.ClientLocalRunInstallationData,
  first : NativeLocalEffectCompilation,
  keyed : @host.ClientKeyedAcquisition,
) -> String raise NativeLocalFileEffectContentIssue {
  let scope = @host.client_request_authority_scope_cid(first.request)
  let binding = @host.local_keyed_captured_content_binding(
    first.definition,
    keyed,
    installation.namespace_id,
    installation.store_authority_cid,
    scope,
    scope,
  ).unwrap_or_else(() => {
    refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
  })
  local_project_mock_relation_wire({
    "content_store_id": Json::string(binding.content_store_id),
    "content_store_cid": Json::string(binding.content_store_cid),
    "workspace_scope_cid": Json::string(binding.workspace_scope_cid),
    "storage_scope": Json::string(binding.storage_scope),
    "retention_class": Json::string(binding.retention_class),
    "expires_at": Json::string(binding.expires_at.unwrap()),
    "availability_evidence_cid": Json::string(binding.availability_evidence_cid),
    "effective_data_policy_cid": Json::string(binding.effective_data_policy_cid),
    "data_classification": Json::string(binding.data_classification),
    "issuer_contract_cid": Json::string(binding.issuer_contract_cid),
    "capture_authority_cid": Json::string(binding.capture_authority_cid),
  }).unwrap_or_else(() => {
    refuse_model_effect_content("LocalOriginalContentBindingUnavailable")
  })
}

///|
/// Capture checked keyed Content for the accepted Model using its original File
/// sources and Store. Each durable activation and page belongs to that Work.
fn[ScopeIssue] NativeLocalFileEffectWork::capture_model_content_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  scope : @host.ClientModelReadScope,
  host : @strategy.CapturedEffectRunDAG,
  keyed : @host.ClientKeyedAcquisition,
  work : NativeClientMockModelWork,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  record_bytes : Int32,
  selected_files : Array[LocalProjectMockFileSource]?,
  connection : String,
  adoption_cid : String,
  source_completed_at : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let first = self.first
  let limits = first._retained_models[0]._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  })
  let files = selected_files.unwrap_or_else(() => {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  })
  let left = ports.with_request(journal, () => {
    @local.prepare_installed_original_composed_keyed_host_input_left(
      run,
      scope,
      compiled,
      first.definition,
      self.model_graph(),
      keyed,
      self.acquisition.captured_inputs,
      host,
      limits.input.rows.operation_entries,
      limits.identity.wire.max_bytes,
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
  let left = match left {
    Some(left) => left
    None => {
      let prefix = ports.with_request(journal, () => {
        @local.start_installed_original_composed_keyed_host_prefix(
          run,
          scope,
          compiled,
          first.definition,
          self.model_graph(),
          keyed,
          self.acquisition.captured_inputs,
          host,
          limits.input,
          limits.measurement,
        ).unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalModelPrefixUnavailable")
        })
      })
      self.prefix = Some(prefix)
      let mut done = false
      while !done {
        // The prefix borrows completed inputs. Retain the existing current
        // Source check at the common prefix quantum.
        for selected in first._retained_sources {
          match selected._retained_reader {
            Rows(binding) => authorize(selected._retained_source, binding.view)
            Files(file, listing) => {
              let binding = file._retained_listings
                .iter()
                .find_first(pair => physical_equal(pair.0, listing))
                .unwrap_or_else(() => {
                  refuse_model_effect_content("LocalOriginalSourceUnavailable")
                }).1
              authorize(selected._retained_source, binding.listing)
            }
          }
        }
        done = ports.with_request(journal, () => {
          match
            @local.advance_client_original_composed_keyed_prefix(prefix, 31).unwrap_or_else(() => {
                refuse_model_effect_content(
                  "LocalOriginalModelPrefixUnavailable",
                )
              },
            ) {
            @compute_local.Complete(_, ..) => true
            @compute_local.Continue(..) => false
            _ =>
              refuse_model_effect_content("LocalOriginalModelPrefixUnavailable")
          }
        })
      }
      ports.with_request(journal, () => {
        @local.complete_client_original_composed_keyed_prefix(
          prefix,
          limits.input.rows.operation_entries,
          limits.identity.wire.max_bytes,
        ).unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalModelKeyedLeftUnavailable")
        })
      })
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
      self.lookup = Some(lookup)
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
      for index, original in self.acquisition.input_originals {
        guard original is WholeEffectInput(source_acquisition, row_acquisition) else {
          refuse_model_effect_content(
            "LocalOriginalLookupSourceEvidenceUnavailable",
          )
        }
        guard self.acquisition.row_captures.get(index) is Some(captured) else {
          refuse_model_effect_content("LocalOriginalSourceCaptureUnavailable")
        }
        match
          @host.prepare_client_keyed_native_whole_source_evidence(
            lookup,
            index,
            source_acquisition,
            row_acquisition,
            captured,
            first.request,
            installation.retention,
            source_completed_at,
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
        model_effect_content_binding(installation, first, keyed),
        response_bytes.to_int(),
      )
    },
  )
  ports.with_request(journal, () => {
    let profile = @host.client_infer_plan_native_keyed_read_profile(
      self.model_graph(),
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    })
    @host.start_client_keyed_lookup_request_plan(
      lookup,
      native_read_profile=Some(profile),
      native_start=Some(
        ((ports.clock)(), native_file_monotonic_now(), adoption_cid),
      ),
    ).unwrap_or_else(() => {
      refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
    })
  })
  for row in 0..<rows {
    ports.with_request(journal, () => {
      let preparation = @host.start_client_keyed_lookup_request(lookup, row).unwrap_or_else(() => {
          refuse_model_effect_content(
            "LocalOriginalModelKeyedRequestUnavailable",
          )
        },
      )
      let mut request = None
      while request is None {
        match @host.advance_client_keyed_lookup_request(lookup, preparation) {
          @host.ClientKeyedRequestContinue(..) => ()
          @host.ClientKeyedRequestComplete(value, ..) => request = Some(value)
          _ =>
            refuse_model_effect_content(
              "LocalOriginalModelKeyedRequestUnavailable",
            )
        }
      }
      @host.retain_client_keyed_lookup_planned_request(lookup, request.unwrap()).unwrap_or_else(() => {
          refuse_model_effect_content("LocalOriginalModelKeyedPlanUnavailable")
        },
      )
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
    let (request, file, binding) = ports.with_request(journal, () => {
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
      let mut selected = None
      for file in files {
        for pair in file._retained_listings {
          let binding = pair.1
          if (file._retained_resolve_identity)(binding, reference) is Some(_) {
            guard selected is None else {
              refuse_model_effect_content(
                "LocalOriginalContentResourceUnavailable",
              )
            }
            selected = Some((file, binding))
          }
        }
      }
      let (file, binding) = selected.unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalContentResourceUnavailable")
      })
      (request, file, binding)
    })
    authorize(file._retained_original, binding.content)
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
    let (content, activation) = ports.with_request(journal, () => {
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
          refuse_model_effect_content("LocalOriginalModelKeyedReadUnavailable")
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
      let activation = @host.prepare_client_keyed_native_activation(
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
        refuse_model_effect_content("LocalOriginalLookupActivationUnavailable")
      })
      (content, activation)
    })
    match work.persist_lookup_activation_in_original_read(activation) {
      Ok(_) => ()
      Err(issue) =>
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalOriginalLookupActivationUnavailable", issue,
        )
    }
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
    match work.persist_lookup_page_in_original_read(content, page) {
      Ok(_) => ()
      Err(issue) =>
        raise NativeLocalFileEffectContentIssue::Model(
          "LocalOriginalLookupPageAdoptionUnavailable", issue,
        )
    }
    ports.with_request(journal, () => {
      let captured = content
        .keyed_capture()
        .unwrap_or_else(() => {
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
    @local.bind_installed_effect_managed_keyed_host(run, host, lookup).unwrap_or_else(() => {
        refuse_model_effect_content("LocalOriginalModelKeyedLookupUnavailable")
      },
    )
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

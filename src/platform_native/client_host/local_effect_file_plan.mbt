///|
pub(all) suberror NativeLocalFileEffectPlanIssue {
  TargetUnavailable
  CapacityUnavailable
  ModelUnavailable
  ModelDemand(NativeLocalEffectModelDemandIssue)
  HttpSourceUnavailable
  Managed(@local.ClientInstalledManagedRunIssue)
}

///|
fn select_native_local_file_effect_writer(
  prepared : @host.PreparedClientEffectComputation,
  header : @syntax.EffectHeader,
  installations : Array[LocalProjectMockWriteInstallation],
  max_work : Int32,
) -> (String, LocalProjectMockWriteInstallation, LocalProjectMockRowBinding)? {
  guard @host.client_effect_member_descriptor(
      prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      max_work,
    )
    is Ok((_, _, kind, target, mapping_ref, mapping_cid, _, _, _)) &&
    select_native_local_file_effect_installation(
      installations, kind, target, mapping_ref, mapping_cid,
    )
    is Some(installation) &&
    installation.target_row() is Some(binding) &&
    (kind != "upsert" || binding.provider.has_ordered_key()) else {
    return None
  }
  Some((kind, installation, binding))
}

///|
fn native_local_file_effect_writers_match(
  prepared : @host.PreparedClientEffectComputation,
  installations : Array[LocalProjectMockWriteInstallation],
) -> Bool {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let count = @syntax.effect_header_count(headers)
  let max_work = @host.client_standard_effect_computation_limits().effects.max_work
  guard count > 0 && count <= max_work else { return false }
  for index in 0..<count {
    guard @syntax.effect_header_at(headers, index) is Some(header) &&
      select_native_local_file_effect_writer(
        prepared, header, installations, max_work,
      )
      is Some(_) else {
      return false
    }
  }
  true
}

///|
/// Prepare the member and row operation budgets for the checked file Effect.
/// Physical file opens, authorization and start claims belong to execution.
pub fn prepare_native_local_file_effect_operation_demand(
  prepared : @host.PreparedClientEffectComputation,
  installations : Array[LocalProjectMockWriteInstallation],
  wire : @execution.RowWireLimits,
  record_bytes : Int32,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
) -> Array[@local.ClientInstalledEffectOperationDemand] raise NativeLocalFileEffectPlanIssue {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let selected = []
  let policy = @host.client_standard_effect_computation_limits()
  let imports = native_local_effect_import_construction(prepared, wire)
  for index in 0..<@syntax.effect_header_count(headers) {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    guard select_native_local_file_effect_writer(
        prepared,
        header,
        installations,
        policy.effects.max_work,
      )
      is Some((kind, installation, binding)) else {
      raise NativeLocalFileEffectPlanIssue::TargetUnavailable
    }
    let stage = @syntax.effect_header_stage(header)
    let id = @syntax.effect_header_id(header)
    let deleting = kind == "delete"
    let creating = kind == "create"
    let upserting = kind == "upsert"
    if creating {
      let program = @checked.effect_program_static_checked_computation(
        @host.prepared_client_effect_computation_candidate(prepared),
      )
      // A Model in this Unit supplies the same checked Result port as a
      // pure projection. CREATE still uses the original insertion controls.
      guard @checked.unit_count(program) == 1 else {
        raise NativeLocalFileEffectPlanIssue::TargetUnavailable
      }
    }
    let physical = (if creating {
      // The Saved application prices the document after observing the actual
      // file length. The preparation Plan only needs fixed insertion controls.
      @row_file.native_relation_file_target_insert_construction(
        binding.provider,
        None,
        None,
      ).map(value => value.0)
    } else if deleting {
      @row_file.native_relation_file_delete_target_io_capacity(binding.provider)
    } else if upserting {
      // Only one locked target branch runs for a row. Keep the normal
      // guarded-update maximum beside the fixed insertion controls.
      @row_file.native_relation_file_target_io_capacity(
        binding.provider,
        installation.write.writable_fields.length(),
      ).bind(update => {
        @row_file.native_relation_file_target_insert_construction(
          binding.provider,
          None,
          None,
        ).bind(insertion => {
          native_file_effect_capacity_envelope(update, insertion.0)
        })
      })
    } else {
      @row_file.native_relation_file_target_io_capacity(
        binding.provider,
        installation.write.writable_fields.length(),
      )
    }).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    // The operation consumes this original completed-row writer, this
    // installation's private review record, and Native Journal codecs. The
    // static Program compiler's 10MiB artifact ceiling is not their input.
    // Include the complete canonical request prefix before its later check:
    // target + changes + full before, six-byte JSON escaping for original
    // binding/Mapping metadata, the original 71-unit version and punctuation.
    let request_bytes = (if creating {
      let bytes = wire.max_bytes.to_int64() +
        192L +
        6L *
        (
          installation.binding.length().to_int64() +
          installation.write.mapping.mapping_cid.length().to_int64()
        )
      if bytes > 2147483647L {
        None
      } else {
        Some(bytes.to_int())
      }
    } else {
      native_file_effect_request_bytes(
        wire,
        binding.limits.page.max_bytes,
        installation.binding,
        installation.write.mapping.mapping_cid,
      )
    }).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let original_capture = native_file_effect_recipe_capacities(
      wire, record_bytes, request_bytes, physical,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let warm_capture = native_file_effect_serial_capture_recipe(
      original_capture,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    // Retain the SAME initial recipe. The first capture grows only for its
    // actual original bodies; its maximum is a refusal bound, not a grant.
    let preview_basis = warm_capture.copy()
    let maximum = warm_capture
    let fixed = warm_capture[0]
    // Preview joins the existing capture after the target reads. Keep the
    // independent recovery allowance and the constructor workspace before
    // then. The original maximum still bounds growth on the same token.
    guard @local.installed_physical_write_preview_capacity(
        record_bytes,
        policy.effects.max_admission_nodes,
        policy.effects.max_admission_depth,
      )
      is Some(preview) else {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    }
    let deferred = @execution.execution_capacity_retained_bytes(preview)
    preview_basis[0] = @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(fixed) - deferred,
      @execution.execution_capacity_execution_bytes(fixed) - deferred,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    // The ongoing export measures each row before decode. Only the actual
    // proposal pairs survive; the original row ceiling remains available.
    preview_basis[1] = @execution.execution_capacity(0L, 0L).unwrap()
    let quantities = preview_basis.copy()
    if index == 0 {
      if @execution.execution_capacity_retained_bytes(imports.0) > 0L {
        quantities[0] = imports.0
        quantities[1] = @execution.execution_capacity(0L, 0L).unwrap()
      }
    }
    maximum[0] = @execution.add_execution_capacity(maximum[0], imports.1).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      },
    )
    let initial = @local.prepare_installed_effect_capture_recipe_extent(
      "native.mock.file.capture", quantities,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let capture = if index == 0 {
      capture_recipes.push(quantities)
      capture_recipes.push(preview_basis)
      @local.prepare_installed_effect_staged_extent(
        initial,
        @local.prepare_installed_effect_capture_recipe_extent(
          "native.mock.file.capture", maximum,
        ).unwrap_or_else(() => {
          raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
        }),
      ).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      })
    } else {
      initial
    }
    let recovery = @local.prepare_installed_effect_capture_recipe_extent(
      "native.mock.file.recovery", original_capture,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    // Initial fixed controls/replacement slots, not another Target document.
    // Actual original changes/before/version refine this SAME staged extent.
    let request_initial = (if creating {
      // The measured member constructor assembles the request without a row
      // child. No target projection or decoded before image exists.
      @execution.execution_capacity(0L, 0L)
    } else {
      native_file_effect_changes_input_capacity(
        binding.limits.page,
        installation.write.mapping.write_fields.length(),
        "",
        "",
        "",
        deleting~,
      )
    }).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let request_maximum = native_file_effect_capacity_envelope(
      quantities[2],
      request_initial,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let request = @local.prepare_installed_effect_staged_extent(
      @local.prepare_installed_effect_operation_extent(
        "native.mock.file.request", request_initial, 0L, false,
      ).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      }),
      @local.prepare_installed_effect_operation_extent(
        "native.mock.file.request", request_maximum, 0L, false,
      ).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      }),
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let (initial_write, maximum_write) = installation
      .file_replacement_bounds(binding)
      .unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      })
    fn write_extent(
      capacity : @execution.ExecutionCapacity,
    ) -> @local.ClientInstalledEffectOperationExtent raise NativeLocalFileEffectPlanIssue {
      @local.prepare_installed_effect_operation_extent(
        "native.mock.file.write",
        capacity,
        2L * binding.limits.page.max_bytes.to_int64(),
        true,
      ).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      })
    }
    let write = @local.prepare_installed_effect_staged_extent(
      write_extent(initial_write),
      write_extent(maximum_write),
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    let rows = [request, write]
    if !creating {
      let read_initial = installation
        .file_target_initial_read_capacity(binding.provider)
        .unwrap_or_else(() => {
          raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
        })
      let read_maximum = installation
        .file_target_read_capacity(binding.provider)
        .unwrap_or_else(() => {
          raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
        })
      let read_maximum = native_file_effect_capacity_envelope(
        physical, read_maximum,
      ).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      })
      for phase in ["capture-target", "apply-target", "resume-target"] {
        let operation = "native.mock.file." + phase
        let maximum = @local.prepare_installed_effect_operation_extent(
          operation,
          if phase == "capture-target" {
            read_maximum
          } else {
            physical
          },
          binding.limits.page.max_bytes.to_int64(),
          true,
        ).unwrap_or_else(() => {
          raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
        })
        let extent = if phase == "capture-target" {
          @local.prepare_installed_effect_staged_extent(
            @local.prepare_installed_effect_operation_extent(
              operation,
              read_initial,
              binding.limits.page.max_bytes.to_int64(),
              true,
            ).unwrap_or_else(() => {
              raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
            }),
            maximum,
          ).unwrap_or_else(() => {
            raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
          })
        } else {
          maximum
        }
        rows.push(extent)
      }
    }
    let controls_per_row = native_file_effect_target_control_capacity(
      quantities[4],
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    })
    selected.push(
      @local.prepare_installed_effect_operation_demand_with_controls(
        prepared,
        stage,
        id,
        [capture, recovery],
        rows,
        controls_per_row,
      ).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      }),
    )
  }
  selected
}

///|
// Additional immutable producer/import metadata, before the actual SAME Plan
// capture operation is borrowed. The existing JSON constructor owns parser,
// Unicode and wire backing; zero here is its additive non-physical basis, not
// a Provider, a spare allowance or a claim of physical Source backing.
pub fn native_local_effect_import_construction(
  prepared : @host.PreparedClientEffectComputation,
  wire : @execution.RowWireLimits,
) -> (@execution.ExecutionCapacity, @execution.ExecutionCapacity) raise NativeLocalFileEffectPlanIssue {
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let program = @checked.effect_program_static_checked_computation(candidate)
  let models = @host.prepared_client_effect_infer_occurrences(prepared).unwrap_or([],
  )
  // The group observation funds its own Unit manifestation here. The
  // serializer's import is counted from its checked Result edge below.
  let model = models.last()
  let headers = @checked.effect_program_static_headers(candidate)
  guard @syntax.effect_header_at(headers, 0) is Some(header) else {
    return (empty, empty)
  }
  let effect_unit = @syntax.effect_header_stage(header)
  let unit = match model {
    Some(occurrence) => @host.client_infer_occurrence_coordinates(occurrence).1
    None => effect_unit
  }
  let direct = @host.select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let sources = @host.client_direct_acquisition_occurrence_count(direct)
  let identity = @checked.source_identity(program)
  let unit_count = @checked.unit_count(program)
  let stage_by_definition : Map[String, Int32] = Map([])
  for stage in 0..<unit_count {
    let definition = @checked.unit_definition_cid(program, stage).unwrap()
    stage_by_definition[definition] = stage
  }
  let producer_stages = Array::make(unit_count, false)
  let mut imports = 0L
  for consumer in 0..<unit_count {
    let count = @checked.unit_result_import_count(program, consumer).unwrap()
    for index in 0..<count {
      let edge = @checked.unit_result_import_at(program, consumer, index).unwrap()
      let site = @context.result_import_type_site(edge.row)
      guard site.stage == consumer &&
        site.requirement is @context.Result(name, original, _) &&
        name == edge.input_name &&
        stage_by_definition.get(edge.producer_unit_definition_cid)
        is Some(stage) &&
        stage < consumer &&
        @context.program_identity_stage_at(identity, stage) is Some(producer) &&
        physical_equal(original, producer) else {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      }
      producer_stages[stage] = true
      imports += 1L
    }
  }
  let host_metadata = model is None &&
    native_effect_uses_host_result_policy(prepared)
  if model is None && sources == 0 && imports == 0L && !host_metadata {
    return (empty, empty)
  }
  // Source receipts and producer Manifests are independent. A stage can own
  // several physical reads, and a checked Result producer can own none.
  if model is Some(_) || imports > 0L {
    for index in 0..<sources {
      let (stage, _, _) = @host.client_direct_acquisition_occurrence_at(
        direct, index,
      ).unwrap()
      producer_stages[stage] = true
    }
  }
  let mut results = 0L
  let mut producers = 0L
  let stages = @checked.checked_stage_results(program)
  for stage, selected in producer_stages {
    if selected || (model is None && stage == unit) {
      let declarations = @stage_results.stage_at(stages, stage).unwrap_or_else(() => {
        raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
      })
      results += @results.count(declarations).to_int64()
    }
    if selected {
      producers += 1L
    }
  }
  let units = sources.to_int64()
  let extra_results = if model is Some(_) {
    let producer = native_local_effect_extra_unit_results(prepared, unit).to_int64()
    if unit != effect_unit {
      producer +
      native_local_effect_extra_unit_results(prepared, effect_unit).to_int64()
    } else {
      producer
    }
  } else {
    0L
  }
  results += extra_results
  // Per Result: Definition/Artifact/Derivation/Ordering. Per import: original
  // observation and derived Relation. Per producer: Invocation, scope and Manifest.
  // The imported combined scope and semantic Invocation add two bodies; the
  // once-selected original-observation retention projection adds one more.
  // Physical inputs retain their request, source policy, Relation, Ordering
  // and Scope; keyed callers borrow those same bodies.
  // A separate consumer also retains its Invocation, scope and Manifest.
  let documents = 4L * results +
    2L * imports +
    5L * units +
    3L * producers +
    3L +
    (if unit != effect_unit { 3L } else { 0L })
  let json = @local.installed_json_effect_response_construction_capacity(
    empty, 16384, 1024, 20,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let r = @execution.checked_preparation_add_product(
    0L,
    @execution.execution_capacity_retained_bytes(json),
    Int64::max(6L, imports + 2L),
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let producer_vectors = if model is None && imports > 0L { 4L } else { 0L }
  let arrays = @execution.preparation_array_representation(
    // Five additional public-evidence vectors retain borrowed original
    // contracts/schema/codec references; no second bodies or rows are made.
    // Producer stages, borrowed captures, retained Units and Manifests.
    units + 2L * producers + 8L + producer_vectors,
    units +
    producer_vectors * producers +
    8L * results +
    imports +
    extra_results,
    true,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let controls = @execution.preparation_representation_cost(
    @execution.compose_preparation_representation([
      arrays,
      {
        // The Source snapshot phase adds one bounded optional extent and
        // one local constructor closure. Also cover a transient emitted
        // usage tuple and the current body's extent and depth options.
        // The scoped Source copy adds its old and new optional counters and
        // the synchronous bridge callback's startup flag and captured slot.
        record_headers: 12L +
        extra_results +
        3L * units +
        2L * producers +
        5L * results +
        3L * imports +
        4L * 4096L * results,
        reference_slots: 27L +
        9L * extra_results +
        32L * units +
        8L * producers +
        24L * results +
        20L * imports +
        8L * 4096L * results,
        // A checked static dependency entry holds its three encoder
        // dimensions until that Result's complete static list is consumed.
        scalar_words: 2L * documents +
        extra_results +
        15L +
        3L * 4096L * results,
        // All static emitted Strings precede their parse callback. Their
        // existing shared byte budget bounds their total original text.
        owned_utf16_units: results * wire.max_bytes.to_int64(),
        owned_wire_bytes: results * wire.max_bytes.to_int64(),
      },
    ]).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    }),
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let retained = @execution.checked_preparation_add_product(r, controls, 1L).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    },
  )
  let workspace = @execution.execution_capacity_execution_bytes(json) -
    @execution.execution_capacity_retained_bytes(json)
  let initial = @execution.execution_capacity(retained, retained + workspace).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    },
  )
  // Each Result's complete dependency set shares max_bytes. Every parsed
  // node consumes a byte. The extra one-byte envelopes bound per-body fixed
  // parser controls/depth stacks (at most the existing 4096 body limit), not
  // another logical byte allowance. This ceiling is never reserved eagerly.
  let maximum_body = @local.installed_effect_normalized_dependency_capacity(
    wire.max_bytes,
    wire.max_bytes,
    wire.max_depth,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let fixed_body = @local.installed_effect_normalized_dependency_capacity(
    1,
    1,
    wire.max_depth,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let metadata = @local.installed_effect_normalized_dependency_capacity(
    16384, 1024, 20,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let retained_max = @execution.checked_preparation_add_product(
    retained,
    @execution.execution_capacity_retained_bytes(metadata),
    documents,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let max_r = @execution.checked_preparation_add_product(
    retained_max,
    @execution.execution_capacity_retained_bytes(maximum_body) +
    4096L * @execution.execution_capacity_retained_bytes(fixed_body),
    2L * results,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let max_e = @execution.checked_preparation_add_product(
    max_r,
    @execution.execution_capacity_execution_bytes(maximum_body) -
    @execution.execution_capacity_retained_bytes(maximum_body) +
    workspace,
    1L,
  ).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let maximum = @execution.execution_capacity(max_r, max_e).unwrap_or_else(() => {
    raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
  })
  let maximum = if host_metadata {
    // The Host retains the original Invocation and every exported
    // Result's metadata together. Dependency bodies, snapshots and review
    // still use the shared direct capture geometry above.
    guard native_local_effect_invocation_metadata_capacity() is Some(invocation) &&
      native_local_effect_artifact_metadata_capacity() is Some(artifact) &&
      @execution.checked_preparation_add_product(
        @execution.execution_capacity_retained_bytes(invocation),
        @execution.execution_capacity_retained_bytes(artifact),
        results,
      )
      is Some(retained) &&
      @execution.execution_capacity(retained, retained) is Some(metadata) &&
      @execution.add_execution_capacity(maximum, metadata) is Some(maximum) else {
      raise NativeLocalFileEffectPlanIssue::CapacityUnavailable
    }
    maximum
  } else {
    maximum
  }
  // Inline Model and direct capture start with the existing warm recipe.
  // Each still retains its own publication evidence as the capture grows.
  (if model is Some(_) && imports > 0L { initial } else { empty }, maximum)
}

///|
// These returned owners remain on the capture through Manifest and review.
// Plan and runtime use the same quotes.
pub fn native_local_effect_invocation_metadata_capacity() -> @execution.ExecutionCapacity? {
  @host.client_protocol_metadata_construction_bytes(16384, 1024L).bind(value => {
    @execution.execution_capacity(value.0, value.0)
  })
}

///|
pub fn native_local_effect_artifact_metadata_capacity() -> @execution.ExecutionCapacity? {
  @host.client_protocol_metadata_construction_bytes(16384, 1024L, copies=5).bind(value => {
      @execution.execution_capacity(value.0, value.0)
    },
  )
}

///|
// Count original declared Results not already supplied by an Effect member.
// No names are synthesized and no Result/Model is executed by this census.
pub fn native_local_effect_extra_unit_results(
  prepared : @host.PreparedClientEffectComputation,
  unit : Int32,
) -> Int32 {
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let program = @checked.effect_program_static_checked_computation(candidate)
  guard @stage_results.stage_at(@checked.checked_stage_results(program), unit)
    is Some(stage) else {
    return 0
  }
  let mut count = 0
  for index in 0..<@results.count(stage) {
    let name = @results.name(@results.result_at(stage, index).unwrap())
    if !native_local_effect_result_consumed(prepared, unit, name) {
      count += 1
    }
  }
  count
}

///|
// Immutable checked declaration selection only; actual pins/export/Artifact
// admission still establish the live original at their existing boundaries.
pub fn native_local_effect_result_consumed(
  prepared : @host.PreparedClientEffectComputation,
  unit : Int32,
  name : String,
) -> Bool {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  for index in 0..<@syntax.effect_header_count(headers) {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    if @syntax.effect_header_stage(header) == unit &&
      @syntax.effect_header_source_result(header) == Some(name) {
      return true
    }
  }
  false
}

///|
/// Quote the Result and proposal constructors with their existing wire.
/// Model capture uses the original Result identity wire at export and
/// projection. The selected File target owns its physical page separately.
fn NativeLocalEffectCompilation::file_effect_capture_wire(
  self : Self,
) -> @execution.RowWireLimits {
  match self._retained_models {
    [selected, ..] => selected._retained_limits.identity.wire
    [] => {
      let limits = local_project_mock_file_limits()
      // Each field needs a value node. The checked schema admits actual rows.
      {
        max_columns: limits.page.max_nodes,
        max_order_work: limits.max_work,
        max_bytes: limits.page.max_bytes,
        max_nodes: limits.page.max_nodes,
        max_depth: limits.page.max_depth,
      }
    }
  }
}

///|
/// Prepare the selected file Effect with the original checked Source slots
/// and the installed Compute provider. The selected profile owns both budgets.
pub fn NativeLocalEffectCompilation::prepare_file_plan(
  self : Self,
  selected : NativeRegisteredEffectInputs,
  installations : Array[LocalProjectMockWriteInstallation],
  contracts : @local.ClientInstalledSequenceContracts,
  wire : @execution.RowWireLimits,
  record_bytes : Int32,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  values~ : @local.ClientLocalValuesInstallationData?,
  model~ : @local.ClientInstalledEffectModelDemand? = None,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @compute_local.ManagedProvider,
  ],
) -> @local.ClientInstalledEffectManagedPlan raise NativeLocalFileEffectPlanIssue {
  guard physical_equal(selected.prepared, self.materials.prepared) else {
    raise NativeLocalFileEffectPlanIssue::Managed(ForeignOriginal)
  }
  let inputs = selected.file_effect_plan_inputs()
  let bodies = self.file_effect_plan_bodies(contracts, values, inputs)
  let operations = prepare_native_local_file_effect_operation_demand(
    self.materials.prepared,
    installations,
    wire,
    record_bytes,
    capture_recipes,
  )
  let plan = self.prepare_checked_file_effect_plan(
    inputs,
    contracts,
    bodies,
    operations,
    model,
    None,
    provider_factory,
  )
  if check_effect_catalog_plan(selected.catalog(), plan) is Err(issue) {
    raise NativeLocalFileEffectPlanIssue::Managed(issue)
  }
  plan
}

///|
priv struct NativeFileEffectPlanInputs {
  sources : Array[@local.ClientInstalledEffectSourceInput]
  protocols : (String, String)?
  transfer_bytes : Array[Int64]
  execution_bytes : Array[Int64]
}

///|
/// Select the installed sequence bodies before lending them to any provider.
/// An additional Model demand does not install omitted Compute capabilities.
fn NativeLocalEffectCompilation::file_effect_plan_bodies(
  self : Self,
  contracts : @local.ClientInstalledSequenceContracts,
  values : @local.ClientLocalValuesInstallationData?,
  inputs : NativeFileEffectPlanInputs,
) -> (String, String?, String?) raise NativeLocalFileEffectPlanIssue {
  if inputs.sources.is_empty() {
    guard native_effect_uses_host_result_policy(self.materials.prepared) &&
      values is Some(original) else {
      raise NativeLocalFileEffectPlanIssue::Managed(Unsupported)
    }
    (original.values_body, original.fragment_body, original.ordered_body)
  } else {
    @local.installed_sequence_bodies(contracts)
  }
}

///|
fn NativeLocalEffectCompilation::prepare_checked_file_effect_plan(
  self : Self,
  inputs : NativeFileEffectPlanInputs,
  contracts : @local.ClientInstalledSequenceContracts,
  bodies : (String, String?, String?),
  operations : Array[@local.ClientInstalledEffectOperationDemand],
  model : @local.ClientInstalledEffectModelDemand?,
  content : @local.ClientInstalledEffectContentPreparation?,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @compute_local.ManagedProvider,
  ],
) -> @local.ClientInstalledEffectManagedPlan raise NativeLocalFileEffectPlanIssue {
  let (query, evidence) = inputs.protocols.unwrap_or(("", ""))
  let (values_body, fragment_body, ordered_body) = bodies
  let plan = match
    @local.prepare_installed_effect_managed_source_plan(
      self.materials.prepared,
      self.request,
      inputs.sources,
      query,
      evidence,
      inputs.transfer_bytes,
      inputs.execution_bytes,
      contracts,
      values_body,
      fragment_body,
      ordered_body,
      operations,
      model~,
      content~,
      provider_factory~,
    ) {
    Ok(value) => value
    Err(issue) => raise NativeLocalFileEffectPlanIssue::Managed(issue)
  }
  guard self.effect_source_readers_match(plan) else {
    raise NativeLocalFileEffectPlanIssue::HttpSourceUnavailable
  }
  plan
}

///|
pub(all) enum NativeLocalFileEffectAdoptionIssue {
  ProjectPlan(NativeLocalFileEffectPlanIssue)
  Plan(@local.ClientInstalledManagedRunIssue)
  Body(@resources.PreparationCapacityIssue)
  ModelBounds
  ModelScope(@local.ClientInstalledManagedRunIssue)
  Adoption(@local.ClientEffectRequestAdoptionIssue)
}

///|
/// Transfer the original Effect body to its Plan in the entered Request.
/// Retain a Model scope before adoption so a failed transition can return it.
pub fn[I] NativeLocalEffectCompilation::adopt_file_plan(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  plan : @local.ClientInstalledEffectManagedPlan,
  body_returned : () -> Unit,
  retain_model_scopes : (Array[@host.ClientModelReadScope]) -> Unit,
  keyed~ : (
    NativeLocalSiteKeyedPlan,
    @local.ClientInstalledSequenceContracts,
    (NativeLocalEffectKeyedFileOriginal) -> Unit,
  )? = None,
) -> Result[
  @local.ClientInstalledManagedRun,
  NativeLocalFileEffectAdoptionIssue,
] {
  match @resources.return_preparation_body_borrow(body) {
    Err(issue) => return Err(Body(issue))
    Ok(_) => body_returned()
  }
  if keyed is Some((site, contracts, retain)) {
    guard self._retained_models.is_empty() else {
      return Err(Plan(ForeignOriginal))
    }
    let graph = @local.prepare_request_effect_keyed_plan(
      parent,
      input,
      site.acquisition,
      contracts,
    ) catch {
      CapacityExceeded(_) => return Err(Plan(InsufficientCapacity))
      Installed(issue) => return Err(Plan(issue))
      _ => return Err(Plan(Unsupported))
    }
    guard @host.client_effect_allowed_keyed_run(
        self.allowed,
        graph,
        self.definition,
      )
      is Ok(compiled) else {
      return Err(Plan(ForeignOriginal))
    }
    match
      @local.prepare_request_effect_keyed_original(
        parent,
        input,
        plan,
        self.materials.compilation,
        compiled,
        self.definition,
        graph,
        site.acquisition,
      ) {
      Err(issue) => return Err(Plan(issue))
      Ok(_) => retain({ site, graph, compiled, })
    }
  }
  let quantities = if self._retained_models
    is [{ provider: HttpModel(_), .. }, ..] {
    guard self.model_compiled is Some(compiled) &&
      native_model_plan_quantities(@host.client_compiled_run_infers(compiled))
      is Some(limits) else {
      return Err(ModelBounds)
    }
    Some(limits)
  } else {
    None
  }
  let scopes = if !self._retained_models.is_empty() {
    match
      @local.prepare_request_effect_models_read_scopes(
        parent,
        input,
        plan,
        quantity_limits=quantities,
      ) {
      Err(issue) => return Err(ModelScope(issue))
      Ok(scopes) => scopes
    }
  } else {
    []
  }
  if !scopes.is_empty() {
    retain_model_scopes(scopes)
  }
  @local.complete_and_adopt_request_effect_run(
    parent,
    input,
    plan,
    self.request,
    scopes,
  ).map_err(issue => Adoption(issue))
}

///|
/// Both UPSERT branches spend the same write occurrence. Only the selected
/// branch grows that occurrence after observing the original file size.
fn LocalProjectMockWriteInstallation::file_replacement_bounds(
  self : Self,
  binding : LocalProjectMockRowBinding,
) -> (@execution.ExecutionCapacity, @execution.ExecutionCapacity)? {
  let operation = self.write.operation
  let fields = if operation == "delete" {
    0
  } else {
    self.write.writable_fields.length()
  }
  guard @row_file.native_relation_file_target_replacement_bounds(
      binding.provider,
      fields,
      inserting=operation == "create",
    )
    is Some((initial, maximum)) else {
    return None
  }
  if operation != "upsert" {
    return Some((initial, maximum))
  }
  guard @row_file.native_relation_file_target_replacement_bounds(
      binding.provider,
      fields,
      inserting=true,
    )
    is Some((insert, upper)) &&
    native_file_effect_capacity_envelope(initial, insert) is Some(initial) &&
    native_file_effect_capacity_envelope(maximum, upper) is Some(maximum) else {
    return None
  }
  Some((initial, maximum))
}

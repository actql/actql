///|
pub(all) suberror NativeLocalFileEffectPlanIssue {
  TargetUnavailable
  CapacityUnavailable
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
  imports : (@execution.ExecutionCapacity, @execution.ExecutionCapacity),
) -> Array[@local.ClientInstalledEffectOperationDemand] raise NativeLocalFileEffectPlanIssue {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let selected = []
  let policy = @host.client_standard_effect_computation_limits()
  for index in 0..<@syntax.effect_header_count(headers) {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    let stage = @syntax.effect_header_stage(header)
    let id = @syntax.effect_header_id(header)
    let descriptor = @host.client_effect_member_descriptor(
      prepared,
      stage,
      id,
      policy.effects.max_work,
    ).unwrap_or_else(() => {
      raise NativeLocalFileEffectPlanIssue::TargetUnavailable
    })
    guard select_native_local_file_effect_installation(
        installations,
        descriptor.2,
        descriptor.3,
        descriptor.4,
        descriptor.5,
      )
      is Some(installation) &&
      installation.target_row() is Some(binding) else {
      raise NativeLocalFileEffectPlanIssue::TargetUnavailable
    }
    let deleting = descriptor.2 == "delete"
    let creating = descriptor.2 == "create"
    let upserting = descriptor.2 == "upsert"
    if upserting && !binding.provider.has_ordered_key() {
      raise NativeLocalFileEffectPlanIssue::TargetUnavailable
    }
    if creating {
      let candidate = @host.prepared_client_effect_computation_candidate(
        prepared,
      )
      let program = @checked.effect_program_static_checked_computation(
        candidate,
      )
      guard @checked.unit_count(program) == 1 &&
        @host.client_effect_direct_acquisition_count(
          prepared,
          policy.effects.max_work,
        )
        is Ok(0) &&
        @host.prepared_client_effect_infer_count(prepared) == Some(0) else {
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
    let quantities = warm_capture.copy()
    let maximum = warm_capture.copy()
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
      capture_recipes.push(warm_capture)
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
    let write = @local.prepare_installed_effect_operation_extent(
      "native.mock.file.write",
      quantities[3],
      2L * binding.limits.page.max_bytes.to_int64(),
      true,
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

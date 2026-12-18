///|
// Original per-row caller custody. The SAME selected operation backs this
// physical child and its escaped before/version until Preview consumes them.
// A completed read is not a write claim or an approval.
priv struct LocalNativeMockEffectTarget {
  operation : @local_values.ClientInstalledEffectOperationBorrow
  child : @checkpoint.EffectReadGate[@row_file.NativeRelationFileTargetIO]
  mut observed : (String, String)?
  mut request_operation : @local_values.ClientInstalledEffectOperationBorrow?
  mut request_input : LocalNativeMockEffectRequestInput?
  mut _retained_request : (String, String)?
  mut charged : Int64
  mut received : Int64
  mut _retained_account_issue : @local_values.ClientInstalledManagedRunIssue?
}

///|
// Original row-scoped input only, retained before fallible child close. It
// grants no permission and cannot select another member/row/operation.
priv struct LocalNativeMockEffectRequestInput {
  value : Json
  before : String
  version : String
  initial : @execution.ExecutionCapacity
}

///|
fn LocalNativeMockEffectTarget::account_bytes(
  self : Self,
) -> Result[Unit, @local_values.ClientInstalledManagedRunIssue] {
  if self.child.original() is Some(child) {
    let (received, submitted) = child.byte_counts()
    if received < self.received || submitted != 0L {
      if self._retained_account_issue is None {
        self._retained_account_issue = Some(ForeignOriginal)
      }
      return Err(ForeignOriginal)
    }
    // Keep the actual receive observation even if charging or a subsequent
    // physical close fails. The child may acknowledge close before this debt
    // can be reconciled; no further file read supplies replacement evidence.
    self.received = received
  }
  let delta = self.received - self.charged
  if delta > 0L {
    match
      @local_values.charge_installed_effect_operation(self.operation, delta) {
      Err(issue) => {
        if self._retained_account_issue is None {
          self._retained_account_issue = Some(issue)
        }
        return Err(issue)
      }
      Ok(_) => self.charged = self.received
    }
  }
  Ok(())
}

///|
fn LocalNativeMockEffectTarget::close(
  self : Self,
) -> Result[Bool, LocalCommandPreparationIssue] {
  let accounted = self.account_bytes()
  // Accounting refusal must not block the same physical child's close. Keep
  // its actual pending/ACK independent from the still-unsettled byte debt.
  match self.child.release((child, _) => child.close()) {
    Err(issue) => return Err(CommandBusinessSource(issue))
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  match accounted {
    Err(issue) => return Err(CommandBusinessEffectProposals(Managed(issue)))
    Ok(_) => ()
  }
  // Drop this caller's escaped DATA before settling its actual backing. The
  // physical child above, not a successful logical result, supplies the ACK.
  self.observed = None
  self.request_input = None
  self._retained_request = None
  if self.request_operation is Some(operation) {
    match @local_values.retire_installed_effect_operation(operation, true) {
      Err(issue) => return Err(CommandBusinessEffectProposals(Managed(issue)))
      Ok(false) => return Ok(false)
      Ok(true) => self.request_operation = None
    }
  }
  @local_values.retire_installed_effect_operation(self.operation, true).map_err(issue => {
      CommandBusinessEffectProposals(Managed(issue))
    },
  )
}

///|
fn LocalCommandBusinessPreparation::observe_mock_effect_targets(
  self : Self,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    state.proposals is Some(proposals) &&
    business.request_run is Some(run) &&
    business.model_work.length() <= 1 &&
    (business.model_work.length() == 1 || state.source_start is Some(_)) &&
    self.original.project is Some(project) &&
    project.mock_declarations is Some(mock) &&
    mock.write_installations is Some(installations) &&
    state.targets.is_empty() else {
    stop("LocalOriginalEffectTargetsUnavailable")
  }
  let work = business.model_work.get(0)
  state.observe_mock_effect_targets_in_original_request(
    run,
    proposals,
    installations,
    (connection, resource) => {
      self.require_mock_effect_source(
        state, run, work, connection, resource, "LocalEffectTargetObservationDenied",
      )
    },
    () => self.require_mock_effect_target_progress(state, run, work),
    task => self.original.with_business_request(self.capture, task),
    issue => self.original.retain_primary(issue),
  )
}

///|
fn LocalCommandBusinessPreparation::require_mock_effect_target_progress(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
  work : @local_host.NativeClientMockModelWork?,
) -> Unit raise ClientStop {
  let issue : LocalCommandPreparationIssue? = if work is Some(model) {
    match model.require_target_read_progress_in_original_read() {
      Ok(_) => None
      Err(issue) => Some(CommandBusinessModel(issue))
    }
  } else {
    guard state.source_start is Some(first) else {
      stop("LocalEffectTargetObservationDenied")
    }
    match
      self.capture.require_effect_work_progress_in_original_read(
        first,
        state.first.request,
        () => self.mock_effect_source_current(state, run),
      ) {
      Ok(Ok(_)) => None
      Ok(Err(issue)) => Some(CommandBusinessEffectStart(issue))
      Err(issue) => Some(CommandAdoption(issue))
    }
  }
  if issue is Some(issue) {
    self.original.retain_primary(issue)
    stop("LocalEffectTargetObservationDenied")
  }
}

///|
// Account checks stay outside the Request frame. The caller supplies its
// original suspend/enter/return boundary around each physical advance.
fn LocalNativeMockEffectPlan::observe_mock_effect_targets_in_original_request(
  state : Self,
  run : @local_values.ClientInstalledManagedRun,
  proposals : LocalNativeMockEffectProposals,
  installations : Array[LocalProjectMockWriteInstallation],
  require_target_read : (String, String) -> Unit raise ClientStop,
  require_progress : () -> Unit raise ClientStop,
  in_request : (() -> Unit raise ClientStop) -> Unit raise ClientStop,
  report : (LocalCommandPreparationIssue) -> Unit,
) -> Unit raise ClientStop {
  guard state.proposals is Some(original) &&
    physical_equal(original, proposals) &&
    state.targets.is_empty() else {
    stop("LocalOriginalEffectTargetsUnavailable")
  }
  let report_proposal = issue => report(CommandBusinessEffectProposals(issue))
  let headers = @checked.effect_program_static_headers(
    @run_host.prepared_client_effect_computation_candidate(
      state._retained_prepared,
    ),
  )
  if @syntax.effect_header_count(headers) != proposals.members.length() {
    stop("LocalOriginalEffectTargetsUnavailable")
  }
  let policy = @run_host.client_standard_effect_computation_limits()
  fn authorize_member(
    index : Int32,
    entry : LocalNativeMockEffectProposalMember,
    read : (
      (
        LocalProjectMockWriteInstallation,
        LocalProjectMockRowBinding,
        Bool,
        Bool,
      ),
    ) -> Unit raise ClientStop,
  ) -> Unit raise ClientStop {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    // The retained Result's liveness follows the original Source backing.
    // Check that borrow in its Request before returning to the Read for
    // target authorization; neither boundary can stand in for the other.
    in_request(() => {
      let input = @strategy.captured_effect_input_at(proposals.inputs, index).unwrap_or_else(() => {
          stop("LocalOriginalEffectTargetsUnavailable")
        },
      )
      if @strategy.captured_effect_input_member_index(input) != index ||
        @strategy.captured_effect_input_stage(input) !=
        @syntax.effect_header_stage(header) {
        stop("LocalOriginalEffectTargetsUnavailable")
      }
    })
    let descriptor = @run_host.client_effect_member_descriptor(
      state._retained_prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      policy.effects.max_work,
    ).unwrap_or_else(() => stop("LocalOriginalEffectTargetsUnavailable"))
    let deleting = descriptor.2 == "delete"
    let upserting = descriptor.2 == "upsert"
    guard installations
      .iter()
      .find_first(value => {
        value.matches_file_operation(descriptor.2) &&
        value.target == descriptor.3 &&
        value.write.mapping.mapping_ref == descriptor.4 &&
        value.write.mapping.mapping_cid == descriptor.5
      })
      is Some(installation) &&
      installation._retained_source._retained_rows
      .iter()
      .find_first(value => {
        value.view.resource == installation.write.mapping.resource
      })
      is Some(binding) else {
      stop("LocalOriginalEffectTargetsUnavailable")
    }
    if descriptor.2 == "create" {
      // The checked CREATE proposal carries values; only approval may
      // enter the file child that tests key absence under its write lock.
      return
    }
    if entry.rows.is_empty() {
      return
    }
    require_target_read(
      installation._retained_source._retained_connection,
      binding.view.resource,
    )
    read((installation, binding, deleting, upserting))
  }
  fn observe_rows(
    index : Int32,
    entry : LocalNativeMockEffectProposalMember,
    target : (
      LocalProjectMockWriteInstallation,
      LocalProjectMockRowBinding,
      Bool,
      Bool,
    ),
  ) -> Unit raise ClientStop {
    let (installation, binding, deleting, upserting) = target
    for row_index, proposal in entry.rows {
      if row_index > 0 {
        require_progress()
      }
      in_request(() => {
        let operation = @local_values.borrow_installed_effect_operation(
            run,
            state._retained_prepared,
            state.first.request,
            state._retained_plan,
            index,
            true,
            2,
            row_index,
            "native.mock.file.capture-target",
          )
          .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
          .native_effect_proposal_with_cause(report_proposal)
        let held : LocalNativeMockEffectTarget = {
          operation,
          child: @checkpoint.EffectReadGate::unopened(),
          observed: None,
          request_operation: None,
          request_input: None,
          _retained_request: None,
          charged: 0L,
          received: 0L,
          _retained_account_issue: None,
        }
        // The original operation and partial child survive every fallible
        // constructor/return. No coordinate or attempt is reissued on error.
        state.targets.push(held)
        let ordered = binding.provider.has_ordered_key()
        let identity = if ordered {
          guard @row_file.native_ordered_target_capture_selector_valid(
            binding.provider,
            proposal.0,
          ) else {
            stop("LocalOriginalEffectSelectorUnavailable")
          }
          proposal.0
        } else {
          let selector = @json.parse(proposal.0) catch {
            _ => stop("LocalOriginalEffectSelectorUnavailable")
          }
          match selector {
            String(identity) if !upserting => identity
            _ => stop("LocalOriginalEffectSelectorUnavailable")
          }
        }
        let initial = if ordered {
          installation.file_target_initial_read_capacity(binding.provider)
        } else {
          None
        }
        let prepare_response = bytes => {
          let capacity = installation.file_target_read_capacity(
            binding.provider,
            response_bytes=Some(bytes),
            ordered_wire_utf16=if ordered {
              Some(identity.length())
            } else {
              None
            },
          )
          // Selector validation has returned. Fund the larger of the two
          // phases on this same staged borrow before opening the Reader.
          let capacity = match initial {
            Some(initial) =>
              capacity.bind(measured => {
                @local_host.native_file_effect_capacity_envelope(
                  initial, measured,
                )
              })
            None => if ordered { None } else { capacity }
          }
          guard capacity is Some(capacity) &&
            @local_values.prepare_installed_effect_operation_extent(
              "native.mock.file.capture-target",
              capacity,
              binding.limits.page.max_bytes.to_int64(),
              true,
            )
            is Ok(extent) else {
            report(
              CommandBusinessEffectProposals(Managed(InsufficientCapacity)),
            )
            return false
          }
          match
            @local_values.begin_installed_effect_operation_input(
              operation, extent,
            ) {
            Ok(_) => true
            Err(issue) => {
              report(CommandBusinessEffectProposals(Managed(issue)))
              false
            }
          }
        }
        let child = match
          (if ordered {
            @row_file.prepare_native_relation_file_ordered_target_io(
              binding.provider,
              installation.write.writable_fields,
              identity,
              if deleting {
                ObserveDeleteTarget
              } else if upserting {
                ObserveOptionalTarget
              } else {
                ObserveTarget
              },
              prepare_response,
            )
          } else if deleting {
            @row_file.prepare_native_relation_file_delete_target_observation(
              binding.provider,
              identity,
              prepare_response,
            )
          } else {
            @row_file.prepare_native_relation_file_target_io(
              binding.provider,
              installation.write.writable_fields,
              identity,
              before_response=Some(prepare_response),
            )
          }) {
          Err(issue) => {
            report(CommandBusinessSource(issue))
            stop("LocalOriginalEffectTargetUnavailable")
          }
          Ok(value) => value
        }
        held.child.install(child)
        @local_values.start_installed_effect_operation(operation)
        .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
        .native_effect_proposal_with_cause(report_proposal)
      })
      let held = state.targets[state.targets.length() - 1]
      let mut complete = false
      while !complete {
        require_progress()
        in_request(() => {
          let result = held.child.open_original().unwrap().advance()
          // Preserve the SAME physical first cause before accounting invokes
          // another fallible boundary. Its byte debt remains independently
          // retained even when that later boundary also refuses.
          if result is Err(issue) {
            report(CommandBusinessSource(issue))
          }
          // Actual receive bytes are charged even when the next projection
          // refuses. TargetIO projects only on a subsequent advance.
          held
          .account_bytes()
          .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
          .native_effect_proposal_with_cause(report_proposal)
          match result {
            Err(_) => stop("LocalOriginalEffectTargetUnavailable")
            Ok(value) => {
              if value {
                let child = held.child.open_original().unwrap()
                // Empty fields are reserved for a completed optional
                // observation that independently verified the original absence.
                held.observed = if upserting && child.target_absent() {
                  Some(("", ""))
                } else {
                  guard child.snapshot() is Some((before, version)) &&
                    !version.is_empty() else {
                    stop("LocalOriginalEffectTargetUnavailable")
                  }
                  Some((before, version))
                }
              }
              complete = value
            }
          }
        })
      }
      require_progress()
      in_request(() => {
        let request = @local_values.retain_installed_effect_operation_construction(
            run,
            state._retained_prepared,
            state.first.request,
            state._retained_plan,
            index,
            true,
            0,
            row_index,
            "native.mock.file.request",
          )
          .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
          .native_effect_proposal_with_cause(report_proposal)
        held.request_operation = Some(request)
        guard held.observed is Some((before, version)) &&
          held.child.open_original() is Some(child) else {
          stop("LocalOriginalEffectTargetUnavailable")
        }
        let received = child.byte_counts().0
        if received < 0L || received > binding.limits.page.max_bytes.to_int64() {
          stop("LocalOriginalEffectRequestUnavailable")
        }
        let capacity = @local_host.native_file_effect_changes_input_capacity(
          binding.limits.page,
          installation.write.mapping.write_fields.length(),
          proposal.1,
          before,
          version,
          deleting~,
        ).unwrap_or_else(() => stop("LocalOriginalEffectRequestUnavailable"))
        let extent = @local_values.prepare_installed_effect_operation_extent(
          "native.mock.file.request", capacity, 0L, false,
        ).unwrap_or_else(() => stop("LocalOriginalEffectRequestUnavailable"))
        @local_values.begin_installed_effect_operation_input(request, extent)
        .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
        .native_effect_proposal_with_cause(report_proposal)
        let changes = @json.parse(proposal.1) catch {
          _ => stop("LocalOriginalEffectChangesUnavailable")
        }
        guard changes is Object(fields) else {
          stop("LocalOriginalEffectChangesUnavailable")
        }
        let value = if deleting {
          if fields.length() != 1 ||
            fields.get("state") != Some(Json::string("not_applicable")) {
            stop("LocalOriginalEffectChangesUnavailable")
          }
          Json::null()
        } else {
          guard fields.length() == 2 &&
            fields.get("state") == Some(Json::string("present")) &&
            fields.get("value") is Some(Object(value)) &&
            value.length() == installation.write.mapping.write_fields.length() &&
            installation.write.mapping.write_fields.all(name => {
              value.contains(name)
            }) else {
            stop("LocalOriginalEffectChangesUnavailable")
          }
          let typed_changes = Json::object(value)
          if !upserting || !version.is_empty() {
            let changes_wire = @local_host.local_project_mock_relation_wire(
              typed_changes,
            ).unwrap_or_else(() => stop("LocalOriginalEffectChangesUnavailable"))
            match child.check_update(changes_wire) {
              Err(issue) => {
                report(CommandBusinessSource(issue))
                stop("LocalOriginalEffectChangesUnavailable")
              }
              Ok(_) => ()
            }
          }
          typed_changes
        }
        held.request_input = Some({ value, before, version, initial: capacity, })
        match held.child.release((original, _) => original.close()) {
          Err(issue) => {
            report(CommandBusinessSource(issue))
            stop("LocalOriginalEffectTargetCleanupPending")
          }
          Ok(false) => stop("LocalOriginalEffectTargetCleanupPending")
          Ok(true) => ()
        }
        held.observed = None
      })
      // The original validation frame has returned; its replacement Bytes,
      // parser/writer temporaries and full Target document are no longer live.
      // Only the retained request input remains on its own same-Plan backing.
      in_request(() => {
        if !@local_values.retire_installed_effect_operation(
            held.operation,
            true,
          )
          .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
          .native_effect_proposal_with_cause(report_proposal) {
          stop("LocalOriginalEffectTargetCleanupPending")
        }
      })
      in_request(() => {
        let request = held.request_operation.unwrap()
        let input = held.request_input.unwrap()
        let capacity = @local_host.native_file_effect_request_json_capacity(
            proposal.0,
            proposal.1,
            input.before,
            installation.binding,
            installation.write.mapping.mapping_cid,
            input.version,
          )
          .bind(final_capacity => {
            @local_host.native_file_effect_capacity_envelope(
              input.initial,
              final_capacity,
            )
          })
          .unwrap_or_else(() => stop("LocalOriginalEffectRequestUnavailable"))
        let extent = @local_values.prepare_installed_effect_operation_extent(
          "native.mock.file.request", capacity, 0L, false,
        ).unwrap_or_else(() => stop("LocalOriginalEffectRequestUnavailable"))
        @local_values.grow_installed_effect_operation_input(request, extent)
        .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
        .native_effect_proposal_with_cause(report_proposal)
        let value = input.value
        let before = input.before
        let version = input.version
        let target = @json.parse(proposal.0) catch {
          _ => stop("LocalOriginalEffectSelectorUnavailable")
        }
        let inserting = upserting && version.is_empty()
        let before = if inserting {
          Json::null()
        } else {
          @json.parse(before) catch {
            _ => stop("LocalOriginalEffectTargetUnavailable")
          }
        }
        // The original guard and before image reach Preview on this request.
        // The DELETE shape carries no requested field values.
        let wire = @local_host.native_mock_effect_file_request_wire(
          installation.binding,
          installation.write.mapping.mapping_cid,
          target,
          value,
          before,
          version,
          deleting~,
          inserting~,
        ).unwrap_or_else(() => stop("LocalOriginalEffectRequestUnavailable"))
        if @utf8.encode(wire).length() >
          policy.program.checking.compilation.artifacts.bytes {
          stop("LocalOriginalEffectRequestUnavailable")
        }
        let cid = "sha256:" +
          @sha.text_hex(wire).unwrap_or_else(() => {
            stop("LocalOriginalEffectRequestUnavailable")
          })
        held._retained_request = Some((wire, cid))
        held.request_input = None
      })
      // Final JSON constructor aliases have returned before output completion.
      in_request(() => {
        let request = held.request_operation.unwrap()
        let wire = held._retained_request.unwrap().0
        @local_values.complete_installed_effect_operation_construction_output(
          request, wire,
        )
        .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
        .native_effect_proposal_with_cause(report_proposal)
      })
    }
  }
  for index in 0..<proposals.members.length() {
    @effect.read_effect_target_member(
      index,
      fn(entry, read) raise ClientStop { authorize_member(index, entry, read) },
      i => proposals.members[i],
      fn(entry, target) raise ClientStop { observe_rows(index, entry, target) },
    )
  }
}

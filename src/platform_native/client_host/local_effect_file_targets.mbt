///|
pub(all) suberror NativeLocalFileEffectTargetIssue {
  Unavailable
  SelectorUnavailable
  RejectedTarget
  WriteValueRefused(NativeLocalEffectWriteValueRefusal)
  ObservationUnavailable
  RequestUnavailable
  ChangesUnavailable
  CleanupPending
  Managed(@local.ClientInstalledManagedRunIssue)
  Physical(@row_file.NativeRelationFileIssue)
}

///|
pub struct NativeLocalEffectWriteValueRefusal {
  field : String
  kind : String
  expected_type : String
}

///|
/// Admit only the declared field and closed reason/type from the connector.
pub fn native_local_effect_write_value_refusal(
  field : String,
  kind : String,
  expected_type : String,
) -> NativeLocalFileEffectTargetIssue {
  if @scalar.ascii_identifier_within(field, 255) &&
    kind is ("format" | "range" | "precision" | "scale" | "null") &&
    expected_type
    is ("array"
    | "boolean"
    | "date"
    | "decimal"
    | "number"
    | "string"
    | "timestamp") {
    WriteValueRefused({ field, kind, expected_type, })
  } else {
    ObservationUnavailable
  }
}

///|
fn[T] Result::effect_target_managed(
  self : Result[T, @local.ClientInstalledManagedRunIssue],
) -> T raise NativeLocalFileEffectTargetIssue {
  match self {
    Ok(value) => value
    Err(issue) => raise Managed(issue)
  }
}

///|
// Original per-row caller custody. The SAME selected operation backs this
// physical child and its escaped before/version until Preview consumes them.
// A completed read is not a write claim or an approval.
struct NativeLocalFileEffectTarget {
  operation : @local.ClientInstalledEffectOperationBorrow
  child : @checkpoint.EffectReadGate[@row_file.NativeRelationFileTargetIO]
  mut observed : (String, String)?
  mut request_operation : @local.ClientInstalledEffectOperationBorrow?
  mut request_input : NativeLocalFileEffectRequestInput?
  mut request : (String, String)?
  mut charged : Int64
  mut received : Int64
  mut _retained_account_issue : @local.ClientInstalledManagedRunIssue?
}

///|
// Original row-scoped input only, retained before fallible child close. It
// grants no permission and cannot select another member/row/operation.
priv struct NativeLocalFileEffectRequestInput {
  value : Json
  before : String
  version : String
  initial : @execution.ExecutionCapacity
}

///|
fn NativeLocalFileEffectTarget::account_bytes(
  self : Self,
) -> Result[Unit, @local.ClientInstalledManagedRunIssue] {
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
    match @local.charge_installed_effect_operation(self.operation, delta) {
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
pub fn NativeLocalFileEffectTarget::close(
  self : Self,
) -> Bool raise NativeLocalFileEffectTargetIssue {
  let accounted = self.account_bytes()
  // Accounting refusal must not block the same physical child's close. Keep
  // its actual pending/ACK independent from the still-unsettled byte debt.
  match self.child.release((child, _) => child.close()) {
    Err(issue) => raise Physical(issue)
    Ok(false) => return false
    Ok(true) => ()
  }
  match accounted {
    Err(issue) => raise Managed(issue)
    Ok(_) => ()
  }
  // Drop this caller's escaped DATA before settling its actual backing. The
  // physical child above, not a successful logical result, supplies the ACK.
  self.observed = None
  self.request_input = None
  self.request = None
  if self.request_operation is Some(operation) {
    match @local.retire_installed_effect_operation(operation, true) {
      Err(issue) => raise Managed(issue)
      Ok(false) => return false
      Ok(true) => self.request_operation = None
    }
  }
  @local.retire_installed_effect_operation(self.operation, true).effect_target_managed()
}

///|
pub fn NativeLocalFileEffectTarget::observed(self : Self) -> (String, String)? {
  self.observed
}

///|
pub fn NativeLocalFileEffectTarget::physical_read_retired(self : Self) -> Bool {
  self.child.original() is None
}

///|
pub fn NativeLocalFileEffectTarget::prepared_request(
  self : Self,
) -> (String, String)? {
  self.request
}

///|
/// Preview and the approved file preflight read the same physical selection
/// using an observation child that cannot open a Writer.
fn LocalProjectMockWriteInstallation::prepare_file_target_observation(
  installation : Self,
  binding : LocalProjectMockRowBinding,
  identity : String,
  deleting : Bool,
  upserting : Bool,
  prepare_response : (Int32) -> Bool,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @row_file.NativeRelationFileTargetIO,
  @row_file.NativeRelationFileIssue,
] {
  if binding.provider.has_ordered_key() {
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
      root_primitives?,
    )
  } else if deleting {
    @row_file.prepare_native_relation_file_delete_target_observation(
      binding.provider,
      identity,
      prepare_response,
      root_primitives?,
    )
  } else {
    @row_file.prepare_native_relation_file_target_io(
      binding.provider,
      installation.write.writable_fields,
      identity,
      before_response=Some(prepare_response),
      root_primitives?,
    )
  }
}

///|
/// Observe the selected targets under the existing Request. The enclosing
/// Read supplies the current authorization and progress around physical turns.
pub fn observe_native_local_file_effect_targets(
  run : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientEffectComputation,
  request : @host.ClientRequestIdentity,
  plan : @local.ClientInstalledEffectManagedPlan,
  inputs : @strategy.CapturedEffectInputs,
  member_count : Int32,
  rows_at : (Int32) -> Array[(String, String)],
  installations : Array[LocalProjectMockWriteInstallation],
  targets : Array[NativeLocalFileEffectTarget],
  require_target_read : (String, String) -> Unit raise Error,
  require_progress : () -> Unit raise Error,
  in_request : (() -> Unit raise Error) -> Unit raise Error,
  report : (NativeLocalFileEffectTargetIssue) -> Unit,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Unit raise Error {
  guard targets.is_empty() else {
    raise NativeLocalFileEffectTargetIssue::Unavailable
  }
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  if @syntax.effect_header_count(headers) != member_count {
    raise NativeLocalFileEffectTargetIssue::Unavailable
  }
  let policy = @host.client_standard_effect_computation_limits()
  fn authorize_member(
    index : Int32,
    rows : Array[(String, String)],
    read : (
      (
        LocalProjectMockWriteInstallation,
        LocalProjectMockRowBinding,
        Bool,
        Bool,
      ),
    ) -> Unit raise Error,
  ) -> Unit raise Error {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    // The retained Result's liveness follows the original Source backing.
    // Check that borrow in its Request before returning to the Read for
    // target authorization; neither boundary can stand in for the other.
    in_request(() => {
      let input = @strategy.captured_effect_input_at(inputs, index).unwrap_or_else(() => {
          raise NativeLocalFileEffectTargetIssue::Unavailable
        },
      )
      if @strategy.captured_effect_input_member_index(input) != index ||
        @strategy.captured_effect_input_stage(input) !=
        @syntax.effect_header_stage(header) {
        raise NativeLocalFileEffectTargetIssue::Unavailable
      }
    })
    let descriptor = @host.client_effect_member_descriptor(
      prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      policy.effects.max_work,
    ).unwrap_or_else(() => raise NativeLocalFileEffectTargetIssue::Unavailable)
    let deleting = descriptor.2 == "delete"
    let upserting = descriptor.2 == "upsert"
    guard select_native_local_file_effect_installation(
        installations,
        descriptor.2,
        descriptor.3,
        descriptor.4,
        descriptor.5,
      )
      is Some(installation) &&
      installation.target_row() is Some(binding) else {
      raise NativeLocalFileEffectTargetIssue::Unavailable
    }
    if descriptor.2 == "create" {
      // The checked CREATE proposal carries values; only approval may
      // enter the file child that tests key absence under its write lock.
      return
    }
    if rows.is_empty() {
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
    rows : Array[(String, String)],
    target : (
      LocalProjectMockWriteInstallation,
      LocalProjectMockRowBinding,
      Bool,
      Bool,
    ),
  ) -> Unit raise Error {
    let (installation, binding, deleting, upserting) = target
    let limits : @checkpoint.WireLimits = {
      max_wire_bytes: local_project_mock_relation_wire_bytes,
      max_nodes: local_project_mock_relation_wire_nodes,
      max_depth: local_project_mock_relation_wire_depth,
    }
    for row_index, proposal in rows {
      if row_index > 0 {
        require_progress()
      }
      in_request(() => {
        let operation = @local.borrow_installed_effect_operation(
          run, prepared, request, plan, index, true, 2, row_index, "native.mock.file.capture-target",
        ).effect_target_managed()
        let held : NativeLocalFileEffectTarget = {
          operation,
          child: @checkpoint.EffectReadGate::unopened(),
          observed: None,
          request_operation: None,
          request_input: None,
          request: None,
          charged: 0L,
          received: 0L,
          _retained_account_issue: None,
        }
        // The original operation and partial child survive every fallible
        // constructor/return. No coordinate or attempt is reissued on error.
        targets.push(held)
        let ordered = binding.provider.has_ordered_key()
        let identity = if ordered {
          guard @row_file.native_ordered_target_capture_selector_valid(
            binding.provider,
            proposal.0,
          ) else {
            raise NativeLocalFileEffectTargetIssue::SelectorUnavailable
          }
          proposal.0
        } else {
          let selector = @json.parse(proposal.0) catch {
            _ => raise NativeLocalFileEffectTargetIssue::SelectorUnavailable
          }
          match selector {
            String(identity) if !upserting => identity
            _ => raise NativeLocalFileEffectTargetIssue::SelectorUnavailable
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
                native_file_effect_capacity_envelope(initial, measured)
              })
            None => if ordered { None } else { capacity }
          }
          guard capacity is Some(capacity) &&
            @local.prepare_installed_effect_operation_extent(
              "native.mock.file.capture-target",
              capacity,
              binding.limits.page.max_bytes.to_int64(),
              true,
            )
            is Ok(extent) else {
            report(Managed(InsufficientCapacity))
            return false
          }
          match
            @local.begin_installed_effect_operation_input(operation, extent) {
            Ok(_) => true
            Err(issue) => {
              report(Managed(issue))
              false
            }
          }
        }
        let child = match
          installation.prepare_file_target_observation(
            binding,
            identity,
            deleting,
            upserting,
            prepare_response,
            root_primitives?,
          ) {
          Err(issue) => {
            report(Physical(issue))
            raise NativeLocalFileEffectTargetIssue::ObservationUnavailable
          }
          Ok(value) => value
        }
        held.child.install(child)
        @local.start_installed_effect_operation(operation).effect_target_managed()
      })
      let held = targets[targets.length() - 1]
      let mut complete = false
      while !complete {
        require_progress()
        in_request(() => {
          let result = held.child.open_original().unwrap().advance()
          // Preserve the SAME physical first cause before accounting invokes
          // another fallible boundary. Its byte debt remains independently
          // retained even when that later boundary also refuses.
          if result is Err(issue) {
            report(Physical(issue))
          }
          // Actual receive bytes are charged even when the next projection
          // refuses. TargetIO projects only on a subsequent advance.
          held.account_bytes().effect_target_managed()
          match result {
            Err(_) =>
              raise NativeLocalFileEffectTargetIssue::ObservationUnavailable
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
                    raise NativeLocalFileEffectTargetIssue::ObservationUnavailable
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
        let request = @local.retain_installed_effect_operation_construction(
          run, prepared, request, plan, index, true, 0, row_index, "native.mock.file.request",
        ).effect_target_managed()
        held.request_operation = Some(request)
        guard held.observed is Some((before, version)) &&
          held.child.open_original() is Some(child) else {
          raise NativeLocalFileEffectTargetIssue::ObservationUnavailable
        }
        let received = child.byte_counts().0
        if received < 0L || received > binding.limits.page.max_bytes.to_int64() {
          raise NativeLocalFileEffectTargetIssue::RequestUnavailable
        }
        let capacity = native_file_effect_changes_input_capacity(
          binding.limits.page,
          installation.write.mapping.write_fields.length(),
          proposal.1,
          before,
          version,
          deleting~,
        ).unwrap_or_else(() => {
          raise NativeLocalFileEffectTargetIssue::RequestUnavailable
        })
        let extent = @local.prepare_installed_effect_operation_extent(
          "native.mock.file.request", capacity, 0L, false,
        ).unwrap_or_else(() => {
          raise NativeLocalFileEffectTargetIssue::RequestUnavailable
        })
        @local.begin_installed_effect_operation_input(request, extent).effect_target_managed()
        let changes = @json.parse(proposal.1) catch {
          _ => raise NativeLocalFileEffectTargetIssue::ChangesUnavailable
        }
        guard changes is Object(fields) else {
          raise NativeLocalFileEffectTargetIssue::ChangesUnavailable
        }
        let value = if deleting {
          if fields.length() != 1 ||
            fields.get("state") != Some(Json::string("not_applicable")) {
            raise NativeLocalFileEffectTargetIssue::ChangesUnavailable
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
            raise NativeLocalFileEffectTargetIssue::ChangesUnavailable
          }
          let typed_changes = Json::object(value)
          if !upserting || !version.is_empty() {
            let changes_wire = local_project_mock_relation_wire(typed_changes).unwrap_or_else(() => {
                raise NativeLocalFileEffectTargetIssue::ChangesUnavailable
              },
            )
            match child.check_update(changes_wire) {
              Err(issue) => {
                report(Physical(issue))
                raise NativeLocalFileEffectTargetIssue::ChangesUnavailable
              }
              Ok(_) => ()
            }
          }
          typed_changes
        }
        held.request_input = Some({ value, before, version, initial: capacity, })
        match held.child.release((original, _) => original.close()) {
          Err(issue) => {
            report(Physical(issue))
            raise NativeLocalFileEffectTargetIssue::CleanupPending
          }
          Ok(false) => raise NativeLocalFileEffectTargetIssue::CleanupPending
          Ok(true) => ()
        }
        held.observed = None
      })
      // The original validation frame has returned; its replacement Bytes,
      // parser/writer temporaries and full Target document are no longer live.
      // Only the retained request input remains on its own same-Plan backing.
      in_request(() => {
        if !@local.retire_installed_effect_operation(held.operation, true).effect_target_managed() {
          raise NativeLocalFileEffectTargetIssue::CleanupPending
        }
      })
      in_request(() => {
        let request = held.request_operation.unwrap()
        let input = held.request_input.unwrap()
        let capacity = native_file_effect_request_json_capacity(
            proposal.0,
            proposal.1,
            input.before,
            installation.binding,
            installation.write.mapping.mapping_cid,
            input.version,
          )
          .bind(final_capacity => {
            native_file_effect_capacity_envelope(input.initial, final_capacity)
          })
          .unwrap_or_else(() => {
            raise NativeLocalFileEffectTargetIssue::RequestUnavailable
          })
        let extent = @local.prepare_installed_effect_operation_extent(
          "native.mock.file.request", capacity, 0L, false,
        ).unwrap_or_else(() => {
          raise NativeLocalFileEffectTargetIssue::RequestUnavailable
        })
        @local.grow_installed_effect_operation_input(request, extent).effect_target_managed()
        let value = input.value
        let before = input.before
        let version = input.version
        let target = @json.parse(proposal.0) catch {
          _ => raise NativeLocalFileEffectTargetIssue::SelectorUnavailable
        }
        let inserting = upserting && version.is_empty()
        let before = if inserting {
          Json::null()
        } else {
          @json.parse(before) catch {
            _ => raise NativeLocalFileEffectTargetIssue::ObservationUnavailable
          }
        }
        // The original guard and before image reach Preview on this request.
        // The DELETE shape carries no requested field values.
        let wire = (installation.codec.preview_request)(
          installation.binding,
          installation.write.mapping.mapping_cid,
          target,
          value,
          before,
          version,
          limits,
          if inserting {
            Insert
          } else if deleting {
            Delete
          } else {
            Update
          },
        ).unwrap_or_else(() => {
          raise NativeLocalFileEffectTargetIssue::RequestUnavailable
        })
        if @utf8.encode(wire).length() >
          policy.program.checking.compilation.artifacts.bytes {
          raise NativeLocalFileEffectTargetIssue::RequestUnavailable
        }
        let cid = "sha256:" +
          @sha.text_hex(wire).unwrap_or_else(() => {
            raise NativeLocalFileEffectTargetIssue::RequestUnavailable
          })
        held.request = Some((wire, cid))
        held.request_input = None
      })
      // Final JSON constructor aliases have returned before output completion.
      in_request(() => {
        let request = held.request_operation.unwrap()
        let wire = held.request.unwrap().0
        @local.complete_installed_effect_operation_construction_output(
          request, wire,
        ).effect_target_managed()
      })
    }
  }
  for index in 0..<member_count {
    @effect.read_effect_target_member(
      index,
      fn(rows, read) raise Error { authorize_member(index, rows, read) },
      index => rows_at(index),
      fn(rows, target) raise Error { observe_rows(index, rows, target) },
    )
  }
}

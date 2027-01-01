///|
// Temporary tuple/Some plus the closed seven-reference callback below. All
// evidence bodies are borrowed from the original Model owner, never copied
// into a second evidence/authority table. Returned wire has its own writer
// construction allowance; a disk quota cannot fund these live constructors.
fn NativeLocalJournalCapture::prepare_model_entry_construction(
  self : NativeLocalJournalCapture,
  output_bytes : Int32?,
  nodes~ : Int32 = 16,
  depth~ : Int32 = 2,
  additional~ : (Int32, Int32, Int32)? = None,
  additional_controls~ : @execution.PreparationRepresentationUnits? = None,
  retain_output~ : Bool = false,
  optional_limit~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.closing &&
    self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) else {
    return Err(OriginalResourceScopePending)
  }
  let controls = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 12L,
    scalar_words: 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  // One closure code pointer plus its seven captured references. This also
  // covers the smaller two-Int/four-reference tuple and its Some wrapper.
  let control_raw = @resources.managed_record_placement(8L, 0L)
  let (retained, execution, raw) = match output_bytes {
    None => (0L, controls, control_raw)
    Some(bytes) => {
      guard journal_row_construction_working(bytes, nodes, depth)
        is Some((retained, execution, raw)) &&
        @execution.checked_preparation_add_product(execution, controls, 1L)
        is Some(total) else {
        return Err(ConfigurationLimit)
      }
      (retained, total, Int64::max(raw, control_raw))
    }
  }
  let (retained, execution, raw) = match additional {
    None => (retained, execution, raw)
    Some((bytes, nodes, depth)) => {
      guard journal_row_construction_working(bytes, nodes, depth)
        is Some((more_retained, more_execution, more_raw)) &&
        @execution.checked_preparation_add_product(retained, more_retained, 1L)
        is Some(total_retained) &&
        @execution.checked_preparation_add_product(
          execution, more_execution, 1L,
        )
        is Some(total_execution) else {
        return Err(ConfigurationLimit)
      }
      (total_retained, total_execution, Int64::max(raw, more_raw))
    }
  }
  let (retained, execution, raw) = match additional_controls {
    None => (retained, execution, raw)
    Some(units) => {
      guard @execution.preparation_representation_cost(units) is Some(bytes) &&
        @execution.checked_preparation_add_product(retained, bytes, 1L)
        is Some(r) &&
        @execution.checked_preparation_add_product(execution, bytes, 1L)
        is Some(e) else {
        return Err(ConfigurationLimit)
      }
      (r, e, Int64::max(raw, bytes))
    }
  }
  let (total_retained, total_execution) = if retain_output {
    let overlap = original.metadata_retained()
    guard @execution.checked_preparation_add_product(overlap, retained, 1L)
      is Some(total_retained) &&
      @execution.checked_preparation_add_product(overlap, execution, 1L)
      is Some(total_execution) else {
      return Err(ConfigurationLimit)
    }
    (total_retained, total_execution)
  } else {
    (retained, execution)
  }
  original.host
  .prepare_domain_original_read_construction(
    original.read,
    total_retained,
    total_execution,
    raw,
    optional_limit~,
  )
  .map_err(issue => OriginalResources(@arena.Read(issue)))
  .map(_ => if retain_output { original.retain_metadata_total(total_retained) })
}

///|
// Private journal metadata only. The three evidence bodies remain exactly
// those admitted by the existing Model owner; no wire is an execution token.
// This is private Entry metadata. Only a selected upstream HTTP producer
// has a reason to retain it. No new object, ordinal, or commit is created.
fn NativeClientMockModelWork::entry_raw_policy(
  self : Self,
) -> Result[String?, NativeClientRunJournalIssue] {
  guard self.provider_role is PortableHttp(http) && http.output_used else {
    return Ok(None)
  }
  guard http.registration is Some(registration) &&
    self.admission is Some(dispatch) &&
    self.scope is Some(scope) &&
    @host.client_model_raw_capture_matches(registration, dispatch, scope) else {
    return Err(ForeignRun)
  }
  Ok(
    Some(
      @publication.run_evidence_value_json(
        @publication.model_raw_capture_policy_value(
          @host.client_model_raw_capture_policy(registration),
        ),
      ),
    ),
  )
}

///|
fn native_model_entry_body(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  slot : Int32,
  call : @publication.RunEvidenceValue,
  attempt : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
  maximum : Int32,
  dependency~ : NativeModelEntryDependency? = None,
  raw_policy~ : String? = None,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  guard native_model_entry_dependency_geometry(dependency)
    is Some((_, nodes, depth)) else {
    return Err(CapacityExceeded)
  }
  try {
    let writer = @encode.writer(maximum, nodes, depth)
    @encode.begin_object(writer)
    @encode.key(writer, "attempt")
    @encode.string_value(writer, @publication.run_evidence_value_json(attempt))
    @encode.key(writer, "authority")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_json(authority),
    )
    @encode.key(writer, "call")
    @encode.string_value(writer, @publication.run_evidence_value_json(call))
    if dependency is Some(original) {
      @encode.key(writer, "dependency")
      emit_native_model_entry_dependency(writer, original)
    }
    if raw_policy is Some(policy) {
      @encode.key(writer, "raw_capture_policy")
      @encode.string_value(writer, policy)
    }
    @encode.key(writer, "request_scope_cid")
    @encode.string_value(writer, @host.client_request_scope_cid(request))
    @encode.key(writer, "run_definition_cid")
    @encode.string_value(
      writer,
      @publication.publication_contract_identity(definition),
    )
    @encode.key(writer, "slot")
    @encode.number_value(writer, slot.to_double())
    @encode.key(writer, "version")
    @encode.string_value(
      writer,
      if dependency is Some(_) {
        native_dependent_model_entry_version
      } else {
        native_plain_model_entry_version
      },
    )
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
// Select the durable prerequisites from the trusted installed Work. The
// original Run is independent of which Model Scope is awaiting approval.
fn NativeClientMockModelWork::matches_original_model_journal_run(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  if !record.dispatch_reserved ||
    !record.physical_start_claimed ||
    @host.client_request_identity_relation(record.request, self.request) !=
    @host.SameRequest ||
    @publication.publication_contract_identity(record.definition) !=
    @publication.publication_contract_identity(self.definition) {
    return false
  }
  match self.provider_role {
    Mock(_) if self.scheduled_mock_store is None =>
      record.effect_material_originals is Some(_)
    Mock(_) if record.effect_material_originals is Some(_) => false
    Mock(_) | PortableHttp(_) => {
      guard record.publication_policy_originals is Some(_) &&
        record.publication_binding is Some(_) else {
        return false
      }
      match self.resumption {
        Some(resumed) if resumed.direct_successor() &&
          resumed.owner is SettledOwner(initial) =>
          initial.matches_run(record) &&
          self.matches_original_model_journal_plan(record)
        Some(resumed) =>
          match resumed.owner {
            CheckpointOwner(claim) => claim.matches_run(record)
            SettledOwner(initial) =>
              initial.saved.inventory.has_replayable_prefix() &&
              initial.matches_run(record)
          }
        None =>
          self.owns_initial_model_run(record) &&
          self.matches_original_model_journal_plan(record)
      }
    }
  }
}

///|
fn NativeClientMockModelWork::matches_original_model_journal_plan(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  let effect = record.effect_material_originals is Some(_)
  let compilation = match self.compiled.compilation {
    @host.Tasks(original) if !effect &&
      @host.client_compiled_run_has_original_definition(
        self.compiled,
        self.definition,
      ) => original
    @host.Effects(allowed) if effect => allowed.compilation.compiled
    _ => return false
  }
  guard compilation.serialization is None ||
    @host.client_task_compilation_terminal_model_content(compilation) is Some(_) else {
    return false
  }
  for plan in compilation.infers {
    if physical_equal(plan, self.graph) {
      return if @host.prepared_client_has_checked_sources(compilation.owner) {
        self.active is Some(active) &&
        @infer.original_composed_model_journal_matches(
          active,
          self.graph,
          self.compiled,
          self.definition,
        )
      } else {
        @strategy.graph_source_free_inputs_complete(
          @host.prepared_client_graph(compilation.owner),
        )
      }
    }
  }
  false
}

///|
// Resuming an approved physical Model call also requires that exact Scope.
fn NativeClientMockModelWork::matches_model_call_journal_run(
  self : Self,
  record : NativeClientRunRecord,
  empty_completion_at~ : String? = None,
) -> Bool {
  guard self.matches_original_model_journal_run(record) else { return false }
  if self.provider_role is Mock(_) && self.scheduled_mock_store is None {
    return true
  }
  match self.resumption {
    Some(resumed) if resumed.direct_successor() => true
    Some({ owner: CheckpointOwner(claim), mode: WaitingSuccessor, .. }) if empty_completion_at
      is Some(at) =>
      claim.permits_entry &&
      claim.owns_recorded_model_response(record, at) &&
      self.scope is Some(scope) &&
      native_model_empty_successor(
        @publication.model_invocation_scope_boundary(claim.original.input.scope).task_index,
        @publication.model_invocation_scope_boundary(scope).task_index,
        Some(@publication.model_invocation_scope_slot_count(scope)),
      ) &&
      self.matches_original_model_journal_plan(record)
    Some(resumed) =>
      resumed.input() is Some(input) &&
      self.scope is Some(scope) &&
      @publication.model_invocation_scope_cid(scope) ==
      @publication.model_invocation_scope_cid(input.scope)
    None => true
  }
}

///|
/// Scope ordinals include a slot suffix. The bare Run CID selects the first
/// invocation before the original input and settlement index are available.
fn initial_model_run_ordinal_key(
  definition_cid : String,
) -> @host.ClientJournalPhysicalKey {
  { namespace_name: "client_model_call_ordinals", key: definition_cid, }
}

///|
/// Persist the exact original entry for the installed single-attempt Model.
/// This observes durable entry only: it neither acknowledges Core nor
/// supplies current dispatch permission. The caller retains the committed
/// outcome BEFORE returning the captured Read, then issues Core's same-entry
/// saved acknowledgement only back inside its original Model execution frame.
/// Existing/ambiguous entries never imply a new save or resend permission.
fn NativeClientMockModelWork::persist_model_entry_original(
  self : Self,
  prepared : @model.ModelPreparedCallSet,
  admission : @host.ClientInferDispatchAdmission,
  entry : @model.ModelCallEntry,
) -> Result[(Int32, String), NativeLocalAdoptionIssue] {
  let request = self.request
  let compiled = self.compiled
  let definition = self.definition
  let capture = self.capture
  match capture.prepare_model_entry_construction(None) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The clock may reenter. Read the original Account and Run after it returns.
  let dependency_at = if self.requires_model_output_dependencies() {
    Some((self.current_time)())
  } else {
    None
  }
  capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    guard self.model_output_dependency_scope_current() &&
      @host.client_infer_dispatch_matches_run(admission, compiled, definition) &&
      @model.model_call_entry_persistence_originals(entry, prepared, admission)
      is Some((count, slot, call, attempt, authority, model_scope)) &&
      count > 0 &&
      slot >= 0 &&
      slot < count else {
      return Err(Journal(ForeignRun))
    }
    let scope = @publication.model_invocation_scope_cid(model_scope)
    let dependency = match self.model_entry_dependency(scope) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    if dependency is Some(_) {
      guard dependency_at is Some(at) else { return Err(Journal(ForeignRun)) }
      let current = match
        @host.client_local_adopted_current_account(material, host.database) {
        Ok(value) => value
        Err(issue) => return Err(local_current_material_issue(issue))
      }
      if self.closing ||
        self.closed ||
        !self.model_output_dependency_scope_current() ||
        !self.model_output_dependency_issuers_current(current, at) {
        return Err(Journal(ForeignRun))
      }
    }
    guard native_model_entry_dependency_geometry(dependency)
      is Some((extra, nodes, depth)) else {
      return Err(Journal(CapacityExceeded))
    }
    // Exact fixed field spelling/punctuation and longest Int spelling. The
    // existing encoder bounds escaped UTF16 by six UTF8 bytes per code unit.
    let raw_policy = match self.entry_raw_policy() {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    let fixed = "{\"attempt\":\"\",\"authority\":\"\",\"call\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"slot\":2147483647,\"version\":\"actql-native-model-call-original/0.1\"}"
      .length()
      .to_int64()
    let metadata = if raw_policy is Some(_) {
      ",\"raw_capture_policy\":\"\"".length().to_int64()
    } else {
      0L
    }
    let units = raw_policy.map(value => value.length().to_int64()).unwrap_or(0L) +
      @publication.run_evidence_value_json(call).length().to_int64() +
      @publication.run_evidence_value_json(attempt).length().to_int64() +
      @publication.run_evidence_value_json(authority).length().to_int64() +
      @host.client_request_scope_cid(request).length().to_int64() +
      @publication.publication_contract_identity(definition).length().to_int64()
    guard @execution.checked_preparation_add_product(
        fixed + extra + metadata,
        units,
        6L,
      )
      is Some(bound) &&
      bound > 0L &&
      bound < 2147483519L &&
      bound <= capture.max_snapshot_bytes else {
      return Err(Journal(CapacityExceeded))
    }
    let original_store = self.original_model_store()
    let checked_store = original_store is Some(_)
    let store_writer = if checked_store { Some((4096, 8, 2)) } else { None }
    let entry_controls : @execution.PreparationRepresentationUnits = {
      record_headers: if checked_store {
        7L
      } else {
        4L
      },
      reference_slots: if checked_store {
        16L
      } else {
        8L
      },
      scalar_words: if checked_store {
        7L
      } else {
        5L
      },
      owned_utf16_units: @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64() + 12L,
      owned_wire_bytes: @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    }
    match
      capture.prepare_model_entry_construction(
        Some(bound.to_int()),
        nodes~,
        depth~,
        additional=store_writer,
        additional_controls=Some(entry_controls),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    // Check the same physical Store as the later settlement, outside of the
    // SQLite transaction. The retained binding only compares inside it.
    let expected_store = match original_store {
      None => None
      Some(store) => {
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        match
          installed_publication_binding(
            self.namespace_id,
            authority,
            device,
            inode,
          ) {
          Ok(value) => Some(value)
          Err(issue) => return Err(Journal(issue))
        }
      }
    }
    let body = match
      native_model_entry_body(
        request,
        definition,
        slot,
        call,
        attempt,
        authority,
        bound.to_int(),
        dependency~,
        raw_policy~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    let table = "client_model_call_originals"
    let key = @publication.run_evidence_value_identity(attempt)
    let ordinal : @host.ClientJournalPhysicalMutation = {
      target: @model.model_call_entry_journal_scope_ordinal_key(scope, slot),
      expected_revision: None,
      body: @utf8.encode(key),
    }
    let dependent_original = if dependency is Some(_) {
      guard self.output_dependencies is Some(staged) &&
        staged.scope is Some((_, bound)) &&
        physical_equal(bound, model_scope) else {
        return Err(Journal(ForeignRun))
      }
      match fund_native_saved_model_selection(operations.reads) {
        Ok(_) => ()
        Err(issue) => return Err(Journal(issue))
      }
      let proof : NativeDependentModelEnteredOriginal = {
        entry,
        scope: model_scope,
        attempt_cid: key,
        entry_digest: "sha256:" + @sha.hex(body),
        extent: body.length().to_int64(),
      }
      Some((staged, proof))
    } else {
      None
    }
    host.journal
    .with_model_clocked_write(
      self.resumption.map(_ => self.current_time),
      operations.reads,
      resume_at => {
        // The clock was sampled after BEGIN. It may reenter, so validate the
        // active Work and read the current Run and Account after it returns.
        guard !self.closing &&
          !self.closed &&
          !self.advancing &&
          self.entry is Some(original) &&
          physical_equal(entry, original) else {
          return Err(ForeignRun)
        }
        let record = match
          host.journal.retained_for_run_observation(request, operations.reads) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        if !self.model_output_dependency_scope_current() ||
          !self.matches_model_call_journal_run(record) ||
          (
            expected_store is Some(binding) &&
            record.publication_binding != Some(binding)
          ) ||
          (checked_store && record.cancellation_requested()) {
          return Err(ForeignRun)
        }
        match (self.resumption, resume_at) {
          (Some(resumed), Some(at)) => {
            let untouched = if resumed.direct_successor() {
              self.restored_model_entries == 0
            } else {
              resumed.mode is ClaimedModel &&
              resumed.inventory() is Some(prefix) &&
              self.restored_model_entries == prefix.inventory.entered_slots &&
              prefix.slots.get(slot) is Some(Untouched)
            }
            guard untouched &&
              capture.operation_scope(
                host,
                material,
                self.principal,
                resumed.connection,
              )
              is Ok(scope_cid) &&
              scope_cid == @host.client_request_authority_scope_cid(request) &&
              self.current_model_execution_account(host, material)
              is Ok(account) else {
              return Err(AuthorizationDenied)
            }
            match resumed.owner {
              CheckpointOwner(claim) =>
                match claim.authorize_current_entry(record, account, at) {
                  Ok(_) => ()
                  Err(issue) => return Err(issue)
                }
              SettledOwner(initial) => {
                guard initial.allows_initial_account(account, at) &&
                  original_store is Some(store) &&
                  store.owns_exclusive_advisory_writer() else {
                  return Err(AuthorizationDenied)
                }
              }
            }
          }
          (None, _) if self.owns_initial_model_run(record) => ()
          _ => return Err(ForeignRun)
        }
        if dependency is Some(_) {
          match host.journal.recheck_model_run_cut(request, operations.reads) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
        }
        // No historical equality/absence shortcut can issue a fresh ACK.
        if self.resumption is Some(restored) && restored.direct_successor() {
          if require_absent_model_attempt(operations.reads, scope, key, slot~)
            is Err(issue) {
            return Err(issue)
          }
        } else {
          match
            read_client_journal_value(
              host.database,
              table,
              key,
              Some(operations.reads),
            ) {
            Ok(_) => return Err(ChangedIntent)
            Err(@sqlite.NotFound) => ()
            Err(issue) => return Err(Physical(issue))
          }
        }
        let usage = match
          read_client_journal_capacity(host.database, table, scope, operations) {
          Ok(value) => value
          Err(@sqlite.NotFound) if slot == 0 =>
            { reserved_bytes: 0L, reserved_objects: 0L, }
          Err(@sqlite.NotFound) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
        let initial_run_ordinal : @host.ClientJournalPhysicalMutation? = if slot ==
          0 &&
          self.resumption is None {
          let target = initial_model_run_ordinal_key(
            @publication.publication_contract_identity(definition),
          )
          match
            (operations.reads.read_bounded)(
              target.namespace_name,
              target.key,
              @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
            ) {
            Err(@sqlite.NotFound) =>
              Some({
                target,
                expected_revision: None,
                body: @utf8.encode(scope),
              })
            Err(issue) => return Err(Physical(issue))
            Ok(row) => {
              guard @model.read_model_call_recovery_ordinal(
                  row.revision,
                  row.body,
                )
                is Ok(_) else {
                return Err(CustodyLost)
              }
              None
            }
          }
        } else {
          None
        }
        let recovered = self.resumption.bind(resumed => {
          resumed.inventory().map(prefix => prefix.inventory)
        })
        // A recovered unanswered Entry still consumes its slot and one row.
        if @model.model_call_predecessor_rows(slot, false, recovered) !=
          Some(usage.reserved_objects) ||
          usage.reserved_objects >= count.to_int64() * 2L {
          return Err(CustodyLost)
        }
        // This is the selected invocation scope's finite journal byte bound,
        // not a namespace-wide history ceiling, memory grant or extra limit.
        // Charge the ordinal with its Entry. The slot still contributes one
        // Entry and one eventual settlement to the scope's object census.
        match
          grow_client_journal_key_capacity(
            host.database,
            table,
            scope,
            usage,
            body.length().to_int64() +
            ordinal.body.length().to_int64() +
            initial_run_ordinal
            .map(row => row.body.length().to_int64())
            .unwrap_or(0L),
            1L,
            capture.max_snapshot_bytes,
            count.to_int64() * 2L,
            operations,
          ) {
          Ok(_) => ()
          Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
          Err(issue) => return Err(Physical(issue))
        }
        let source_handoff = if self.resumption is None &&
          self.first_start is Some(first) &&
          first.pending_source_handoff() is Some((claim, original)) {
          let current = fn() -> Result[Unit, NativeClientRunJournalIssue] {
            guard !self.closing &&
              !self.closed &&
              !self.advancing &&
              self.owns_initial_model_run(record) &&
              self.current_model_execution_account(host, material)
              is Ok(account) &&
              account.configuration_cid() == claim.review.configuration_cid else {
              return Err(AuthorizationDenied)
            }
            Ok(())
          }
          match
            capture.stage_source_read_handoff(
              host,
              operations,
              first,
              claim,
              original,
              FirstModelEntry,
              current,
            ) {
            Ok(revision) => Some((first, claim, revision))
            Err(issue) => return Err(issue)
          }
        } else {
          None
        }
        insert_client_journal_value(host.database, table, key, body, operations)
        .bind(_ => {
          apply_client_journal_mutation(host.database, ordinal, operations)
        })
        .bind(_ => {
          match initial_run_ordinal {
            Some(row) =>
              apply_client_journal_mutation(host.database, row, operations).map(_ => {
                  ()
                },
              )
            None => Ok(())
          }
        })
        .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
        .bind(_ => {
          if source_handoff is Some((_, claim, _)) &&
            claim.require_current_replacement((claim.clock)()) is Err(issue) {
            return Err(issue)
          }
          Ok((dependent_original, source_handoff))
        })
      },
    )
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    .map(pair => {
      let (original, handoff) = pair
      if handoff is Some((first, claim, revision)) {
        first.acknowledge_source_handoff(claim, revision)
      }
      if original is Some((staged, proof)) {
        staged.entered = Some(proof)
      }
      (slot, key)
    })
  })
}

///|
// Waiting and Entry may wait for BEGIN. Their expiry checks use the time
// observed inside that Write, before reading the Run and Account.
fn[T] NativeClientRunJournal::with_model_clocked_write(
  self : Self,
  clock : (() -> String)?,
  reads : NativeClientJournalReadAccess,
  stage : (String?) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeClientRunJournalIssue] {
  self.transaction_with_reads(
    () => stage(clock.map(now => now())),
    reads=Some(reads),
  )
}

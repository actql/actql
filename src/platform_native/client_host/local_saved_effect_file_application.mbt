///|
pub(all) enum NativeLocalSavedEffectApplicationIssue {
  Journal(NativeLocalStoreOperationIssue)
  Publication(NativeLocalSavedEffectPublicationIssue)
  Resume(NativeLocalInitialHostAttestationIssue)
  Entry(@arena.InstalledArenaNonModelWorkEntryIssue)
  Physical(@row_file.NativeRelationFileIssue)
  Resource(@resources.LedgerIssue)
}

///|
pub(all) suberror NativeLocalSavedEffectApplicationStop {
  SavedEffectApplicationInterrupted(String)
  SavedEffectApplicationAdmission(NativeLocalSavedEffectApplicationIssue)
}

///|
// Retain the acknowledged physical result with its exact original dispatch.
// This record has no Target IO or permission to issue another dispatch.
pub struct NativePendingFileEffectResponse {
  continuation : NativeLocalEffectResumeOriginal
  dispatch : NativeClientEffectDispatchClaim
  row : NativeLocalSavedEffectFileRow
  locator : @effect.LogicalItemLocator
  key : @effect.EffectDispatchKey
  basis : @effect.EffectLedgerBasis
  ack : @row_file.NativeRelationFileReplacementAck
}

///|
fn[T] require_saved_effect_application_admission(
  result : Result[T, NativeLocalSavedEffectApplicationIssue],
) -> T raise NativeLocalSavedEffectApplicationStop {
  match result {
    Ok(value) => value
    Err(issue) => raise SavedEffectApplicationAdmission(issue)
  }
}

///|
fn[T] stop_saved_effect_application_value(
  message : String,
) -> T raise NativeLocalSavedEffectApplicationStop {
  raise SavedEffectApplicationInterrupted(message)
}

///|
// SQL/current calls occur only in the SAME original Journal coordinator. In
// particular, no business/FS scope is entered with this flight still open.
fn[T] in_saved_effect_application_journal(
  operation : NativeLocalStoreOperation,
  call : () -> T raise,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> T raise {
  require_saved_effect_application_admission(
    operation.begin_captured_journal_read().map_err(issue => Journal(issue)),
  )
  |> ignore
  let result = Ok(call()) catch { issue => Err(issue) }
  let returned = operation.finish_captured_journal_read()
  if returned is Err(issue) {
    retain(Journal(issue))
  }
  match (result, returned) {
    (Ok(value), Ok(_)) => value
    (Err(issue), _) => raise issue
    (Ok(_), Err(_)) =>
      stop_saved_effect_application_value(
        "LocalCheckpointReadReturnUnavailable",
      )
  }
}

///|
// Same current Account's Effect decision, bound to the actual original signed
// Set approval. A technical Mapping, claim or unresolved Delegate grants no
// write. The existing row/lease fence remains independently required before IO.
fn require_saved_effect_file_write(
  capture : NativeLocalJournalCapture,
  continuation : NativeLocalEffectResumeOriginal,
  row : NativeLocalSavedEffectFileRow,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> Unit raise NativeLocalSavedEffectApplicationStop {
  match
    continuation.authorize_saved_file_effect_in_original_read(
      capture,
      row._retained_member_index,
      row._retained_installation._retained_source._retained_declaration,
      row._retained_installation.write.mapping,
      row._retained_installation.binding,
      row._retained_installation.write.operation,
    ) {
    Ok(_) => ()
    Err(issue) => {
      retain(Resume(issue))
      stop_saved_effect_application_value("LocalOriginalEffectWriteDenied")
    }
  }
}

///|
// Invoked only by the current original child after actual FS metadata and
// BEFORE lock/Reader/body. The restoration and all earlier ACKs still cohold.
// Totals grow monotonically; no logical work or transfer debit is refunded.
fn NativeLocalSavedEffectFileWork::prepare_response_construction(
  work : Self,
  row : NativeLocalSavedEffectFileRow,
  ledger : @resources.Ledger,
  bytes : Int32,
  row_count : Int32,
  current : () -> Bool,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> Bool {
  guard work.entry is Some(entry) &&
    work.application_base_retained is Some(base) &&
    row.file_write_construction(Some(bytes)) is Some((physical, raw)) &&
    saved_effect_file_application_capacity(
      row_count,
      physical,
      work.retained_ack_bytes,
    )
    is Some(phase) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_retained_bytes(phase),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_execution_bytes(phase),
      1L,
    )
    is Some(peak) &&
    @execution.execution_capacity(
      Int64::max(
        @execution.execution_capacity_retained_bytes(work.capacity),
        retained,
      ),
      Int64::max(
        @execution.execution_capacity_execution_bytes(work.capacity),
        peak,
      ),
    )
    is Some(capacity) else {
    return false
  }
  work.capacity = capacity
  match
    entry.prepare_constructor_in_entered_scope(
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
      raw,
      entered_ledger=Some(ledger),
    ) {
    Err(issue) => {
      retain(Entry(issue))
      false
    }
    Ok(_) =>
      current() && work.child is Some(_) && entry.matches_business_scope(false)
  }
}

///|
fn saved_effect_file_reserve_transfer(
  ledger : @resources.Ledger,
  max_page_bytes : Int32,
) -> Result[@resources.Reservation, @resources.LedgerIssue] {
  let transfer = max_page_bytes.to_int64() * 2L
  // SAME entry already funds the child's complete R/E working envelope.
  // This token accounts the actual IO attempt and transfer, not another E peak.
  @resources.reserve_attempt(ledger, transfer, 0L, 0L)
}

///|
fn NativeLocalSavedEffectFileWork::enter_application(
  work : Self,
  capacity : @execution.ExecutionCapacity,
  initial_raw : Int64,
  execution : @arena.InstalledArenaRetainedExecution,
  in_business : (() -> Unit raise) -> Unit raise,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> Unit raise {
  guard work.application_base_retained is None else {
    stop_saved_effect_application_value("LocalOriginalEffectEntryUnavailable")
  }
  work.application_base_retained = Some(
    @execution.execution_capacity_retained_bytes(work.capacity),
  )
  // The last restoration constructor backed only its own original window.
  // A Read-side logical resize cannot acquire more business backing. Retain
  // the attempted full phase first, then enter the SAME original business
  // constructor below: it acquires usable storage BEFORE resizing this token.
  work.capacity = saved_effect_file_next_phase_capacity(work.capacity, capacity).unwrap_or_else(() => {
      stop_saved_effect_application_value(
        "LocalOriginalEffectCapacityUnavailable",
      )
    },
  )
  let capacity = work.capacity
  in_business(() => {
    let entry = work.entry.unwrap()
    let frame = match @resources.managed_allocator_geometry() {
      Some((header, _, _, array_header, pointer)) =>
        Int64::max(header, array_header) + 64L * pointer
      None => 0L
    }
    // This immediate original Ledger/entered-controller frame has at most
    //64 slots; variable IO backing is the separately admitted full capacity.
    match
      entry.prepare_constructor_in_entered_scope(
        @execution.execution_capacity_retained_bytes(capacity),
        @execution.execution_capacity_execution_bytes(capacity),
        Int64::max(initial_raw, frame),
      ) {
      Ok(_) => ()
      Err(issue) => {
        retain(Entry(issue))
        stop_saved_effect_application_value(
          "LocalOriginalEffectEntryUnavailable",
        )
      }
    }
    let ledger = entry
      .take_entered_ledger(
        execution,
        @execution.execution_capacity_retained_bytes(capacity),
        @execution.execution_capacity_execution_bytes(capacity),
      )
      .unwrap_or_else(() => {
        stop_saved_effect_application_value(
          "LocalOriginalEffectEntryUnavailable",
        )
      })
    work.ledger = Some(ledger)
  })
}

///|
fn claim_saved_effect_application(
  operation : NativeLocalStoreOperation,
  continuation : NativeLocalEffectResumeOriginal,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
  registered_grants~ : Bool = false,
) -> Unit raise {
  in_saved_effect_application_journal(
    operation,
    () => {
      let claimed = if registered_grants && !continuation.settlement_only {
        continuation.claim_original_resume(
          30000L,
          expected_revision=Some(continuation.record.revision),
          registered_grants=true,
        )
      } else {
        continuation.claim(30000L)
      }
      match claimed {
        Ok(Claimed(_)) => ()
        Ok(_) =>
          stop_saved_effect_application_value(
            "LocalOriginalEffectSettlementOnly",
          )
        Err(issue) => {
          retain(Resume(issue))
          stop_saved_effect_application_value(
            "LocalOriginalEffectClaimUnavailable",
          )
        }
      }
    },
    retain,
  )
}

///|
/// Apply the approved file rows under the original retained execution and
/// Journal. The caller only lends its existing business scope and owns cleanup.
pub fn NativeLocalSavedEffectFileWork::apply_in_original_read(
  work : Self,
  capture : NativeLocalJournalCapture,
  continuation : NativeLocalEffectResumeOriginal,
  capacity : @execution.ExecutionCapacity,
  initial_raw : Int64,
  execution : @arena.InstalledArenaRetainedExecution,
  operation : NativeLocalStoreOperation,
  rows : Array[NativeLocalSavedEffectFileRow],
  in_business : (() -> Unit raise) -> Unit raise,
  current : () -> Bool,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> Unit raise {
  native_timing_begin(36)
  defer native_timing_end(36)
  continuation
  .prepare_saved_publication_construction_in_original_read()
  .map_err(issue => Publication(issue))
  |> require_saved_effect_application_admission
  continuation
  .prepare_file_application_controls_in_original_read()
  .map_err(issue => Resume(issue))
  |> require_saved_effect_application_admission
  work.enter_application(capacity, initial_raw, execution, in_business, retain)
  claim_saved_effect_application(operation, continuation, retain)
  let root_primitives = capture.session.retained_product.bind(product => {
    product.root_primitives
  })
  // Claim is ownership only. Admit every actual target's current Effect tuple
  // against that SAME original signed Set before the first row dispatch.
  for row in rows {
    require_saved_effect_file_write(capture, continuation, row, retain)
  }
  for row in rows {
    let member_index = row._retained_member_index
    let ordinal = row._retained_row_ordinal
    let original = continuation
      .application_original_in_original_read()
      .unwrap_or_else(() => {
        stop_saved_effect_application_value(
          "LocalCheckpointOriginalUnavailable",
        )
      })
    let (locator, key, basis) = continuation
      .prepare_application_file_row_in_original_read(
        member_index,
        ordinal,
        row.request_cid,
      )
      .unwrap_or_else(() => {
        stop_saved_effect_application_value("LocalOriginalEffectRowUnavailable")
      })
    require_saved_effect_file_write(capture, continuation, row, retain)
    let dispatch = in_saved_effect_application_journal(
      operation,
      () => {
        match
          continuation.dispatch_row(
            original.effect_preview(),
            member_index,
            ordinal,
            locator,
            key,
            basis,
          ) {
          Ok(DispatchRecorded(value)) => value
          Ok(_) =>
            stop_saved_effect_application_value("LocalOriginalEffectRowNoSend")
          Err(issue) => {
            retain(Resume(issue))
            stop_saved_effect_application_value(
              "LocalOriginalEffectDispatchUnavailable",
            )
          }
        }
      },
      retain,
    )
    if native_acceptance_enabled() {
      native_acceptance_identity(
        5,
        ordinal,
        @effect.effect_dispatch_key_cid(key),
      )
    }
    // Only this application's last acknowledged replacement of the exact file
    // sets its next physical generation. Logical target authority stays with
    // the current row and provider, even when another collection wrote last.
    let selection = row._retained_row_binding._retained_selection
    let mut predecessor = None
    for (prior, ack) in work.acknowledgments {
      if prior.directory == selection.directory && prior.name == selection.name {
        predecessor = Some(ack)
      }
    }
    in_business(() => {
      let ledger = work.ledger.unwrap()
      let reservation = saved_effect_file_reserve_transfer(
        ledger,
        row._retained_row_binding.limits.page.max_bytes,
      ).map_err(issue => NativeLocalSavedEffectApplicationIssue::Resource(issue))
      let reservation = require_saved_effect_application_admission(reservation)
      work.reservation = Some(reservation)
      let operation = row._retained_installation.write.operation
      let staging = "actql-" +
        operation +
        "-" +
        member_index.to_string() +
        "-" +
        ordinal.to_string()
      let holder : Ref[@row_file.NativeRelationFileTargetIO?] = Ref(None)
      let prepare_response = bytes => {
        guard holder.val is Some(child) &&
          work.child is Some(actual) &&
          physical_equal(child, actual) &&
          current() &&
          work.ledger is Some(original) &&
          physical_equal(original, ledger) else {
          return false
        }
        work.prepare_response_construction(
          row,
          ledger,
          bytes,
          rows.length(),
          current,
          retain,
        )
      }
      let child = match
        row.prepare_file_write(
          staging,
          prepare_response,
          predecessor,
          root_primitives?,
        ) {
        Ok(value) => value
        Err(TargetUnavailable) =>
          stop_saved_effect_application_value(
            "LocalOriginalEffectTargetUnavailable",
          )
        Err(Physical(issue)) => {
          retain(Physical(issue))
          stop_saved_effect_application_value(
            "LocalOriginalEffectTargetUnavailable",
          )
        }
      }
      holder.val = Some(child)
      work.child = Some(child)
      require_saved_effect_application_admission(
        @resources.consume_reserved_attempt(ledger, reservation).map_err(issue => {
          Resource(issue)
        }),
      )
      work.received = 0L
      work.submitted = 0L
    })
    let mut complete = false
    for _ in 0..<row._retained_row_binding.limits.max_work {
      require_saved_effect_file_write(capture, continuation, row, retain)
      in_saved_effect_application_journal(
        operation,
        () => {
          match continuation.fence() {
            Ok(Current) => ()
            Ok(_) =>
              stop_saved_effect_application_value(
                "LocalOriginalEffectFenceUnavailable",
              )
            Err(issue) => {
              retain(Resume(issue))
              stop_saved_effect_application_value(
                "LocalOriginalEffectFenceUnavailable",
              )
            }
          }
        },
        retain,
      )
      in_business(() => {
        let child = work.child.unwrap()
        let result = child.advance()
        // Preserve actual physical failure before any later accounting failure.
        if result is Err(issue) {
          retain(Physical(issue))
        }
        let (received, submitted) = child.byte_counts()
        if received < work.received || submitted < work.submitted {
          stop_saved_effect_application_value(
            "LocalOriginalEffectTransferUnavailable",
          )
        }
        let ledger = work.ledger.unwrap()
        let reservation = work.reservation.unwrap()
        require_saved_effect_application_admission(
          @resources.charge_transfer(
            ledger,
            reservation,
            received - work.received,
          ).map_err(issue => {
            NativeLocalSavedEffectApplicationIssue::Resource(issue)
          }),
        )
        work.received = received
        let charged = if result is Err(_) {
          @resources.mark_transfer_uncertain(
            ledger,
            reservation,
            submitted - work.submitted,
          )
        } else {
          @resources.charge_transfer(
            ledger,
            reservation,
            submitted - work.submitted,
          )
        }
        require_saved_effect_application_admission(
          charged.map_err(issue => Resource(issue)),
        )
        work.submitted = submitted
        match result {
          Ok(value) => complete = value
          Err(_) =>
            stop_saved_effect_application_value(
              "LocalOriginalEffectTargetFailed",
            )
        }
      })
      if complete {
        break
      }
    }
    if !complete {
      stop_saved_effect_application_value("LocalOriginalEffectTargetWorkLimit")
    }
    in_business(() => {
      let child = work.child.unwrap()
      let ack = child
        .replacement_acknowledgment()
        .unwrap_or_else(() => {
          stop_saved_effect_application_value(
            "LocalOriginalEffectReplacementUnacknowledged",
          )
        })
      // Retain SAME ACK/body before close or its scope return can fail.
      let ack_bytes = @execution.checked_preparation_add_product(
        work.retained_ack_bytes,
        ack.replacement().length().to_int64(),
        1L,
      ).unwrap_or_else(() => {
        stop_saved_effect_application_value(
          "LocalOriginalEffectCapacityUnavailable",
        )
      })
      work.acknowledgments.push((selection, ack))
      work.retained_ack_bytes = ack_bytes
      work.response_pending = Some({
        continuation,
        dispatch,
        row,
        locator,
        key,
        basis,
        ack,
      })
      match child.close() {
        Ok(true) => work.child = None
        Ok(false) =>
          stop_saved_effect_application_value(
            "LocalOriginalEffectTargetCleanupPending",
          )
        Err(issue) => {
          retain(Physical(issue))
          stop_saved_effect_application_value(
            "LocalOriginalEffectTargetCleanupPending",
          )
        }
      }
      require_saved_effect_application_admission(
        @resources.settle_reservation(
          work.ledger.unwrap(),
          work.reservation.unwrap(),
        ).map_err(issue => {
          NativeLocalSavedEffectApplicationIssue::Resource(issue)
        }),
      )
      work.reservation = None
    })
    if native_acceptance_enabled() {
      native_acceptance_identity(
        8,
        ordinal,
        @effect.effect_dispatch_key_cid(key),
      )
    }
    work.confirm_pending_file_response(operation, retain) catch {
      SavedEffectApplicationAdmission(
        Resume(HostAttestationJournal(Physical(@sqlite.Busy))),
      ) => work.confirm_pending_file_response(operation, retain)
      issue => raise issue
    }
  }
}

///|
/// Confirm the saved response using its original physical ACK. Repeated
/// Journal calls compare the same immutable response and terminal receipt.
fn NativeLocalSavedEffectFileWork::confirm_pending_file_response(
  self : Self,
  operation : NativeLocalStoreOperation,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> Unit raise {
  guard self.response_pending is Some(pending) else { return }
  let { continuation, dispatch, row, locator, key, basis, ack, } = pending
  if ack.identity() != row.identity {
    stop_saved_effect_application_value("LocalOriginalEffectAckForeignRow")
  }
  let member_index = row._retained_member_index
  let ordinal = row._retained_row_ordinal
  let (receipt, head) = in_saved_effect_application_journal(
    operation,
    () => {
      continuation
      .record_file_row_receipt_in_original_read(
        dispatch,
        member_index,
        ordinal,
        locator,
        key,
        row._retained_installation.binding,
        row.target_cid,
        row.request_cid,
        ack,
        row.outcome_template,
        row._retained_row_binding.limits.page.max_bytes,
      )
      .map_err(issue => Resume(issue))
      |> require_saved_effect_application_admission
    },
    retain,
  )
  if native_acceptance_enabled() {
    native_acceptance_identity(
      11,
      ordinal,
      @publication.publication_contract_identity(receipt),
    )
  }
  self.receipts.push({
    member_index,
    ordinal,
    locator,
    key,
    basis,
    head,
    receipt,
  })
  self.response_pending = None
}

///|
/// Return the held response on the same open Journal before retiring File Work.
pub fn NativeLocalSavedEffectFileWork::return_pending_file_response(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalSavedEffectApplicationIssue] {
  try {
    self.confirm_pending_file_response(operation, _ => ())
    Ok(())
  } catch {
    SavedEffectApplicationAdmission(
      Resume(
        HostAttestationJournal(AuthorizationDenied)
        | HostAttestationOriginal(Journal(AuthorizationDenied)),
      ),
    ) => self.retain_pending_file_unknown(operation)
    SavedEffectApplicationAdmission(issue) => Err(issue)
    _ => Err(Resume(HostAttestationUnavailable))
  }
}

///|
fn NativeLocalSavedEffectFileWork::retain_pending_file_unknown(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalSavedEffectApplicationIssue] {
  guard self.response_pending is Some({ continuation, dispatch, locator, .. }) &&
    continuation.subject is Some(SavedSigningSubject(read)) &&
    continuation.action is Some(Claimed(claim)) &&
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) else {
    return Err(Resume(HostAttestationUnavailable))
  }
  try {
    in_saved_effect_application_journal(
      operation,
      () => {
        read.owner.capture
        .with_current_adoption_material_in_original_read((host, _, access) => {
          guard physical_equal(host, continuation.host) &&
            physical_equal(host.journal, dispatch.journal) else {
            return Err(CustodyLost)
          }
          host.journal
          .record_effect_row_unknown_with_operations(
            dispatch,
            access,
            abandoned=(claim.intent_id, claim.claim, locator, at),
          )
          .map_err(issue => Journal(issue))
        })
        .map_err(issue => Resume(HostAttestationOriginal(issue)))
        |> require_saved_effect_application_admission
        |> ignore
      },
      _ => (),
    )
    self.response_pending = None
    Ok(())
  } catch {
    SavedEffectApplicationAdmission(issue) => Err(issue)
    _ => Err(Resume(HostAttestationUnavailable))
  }
}

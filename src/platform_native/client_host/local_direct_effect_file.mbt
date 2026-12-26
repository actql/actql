///|
/// One spent occurrence, its physical child and its acknowledged replacement
/// remain in the initial Work until cleanup. Only the journal can settle it.
struct NativeDirectFileWrite {
  operation : @local.ClientInstalledEffectOperationBorrow
  mut child : @row_file.NativeRelationFileTargetIO?
  mut ack : @row_file.NativeRelationFileReplacementAck?
  mut received : Int64
  mut submitted : Int64
  mut uncertain : Bool
}

///|
fn NativeDirectFileWrite::account_transfer(
  self : Self,
  received : Int64,
  submitted : Int64,
  uncertain : Bool,
) -> Result[Unit, @local.ClientInstalledManagedRunIssue] {
  self.uncertain = self.uncertain || uncertain
  if received < self.received || submitted < self.submitted {
    return Err(ForeignOriginal)
  }
  if received > self.received {
    if @local.charge_installed_effect_operation(
        self.operation,
        received - self.received,
      )
      is Err(issue) {
      return Err(issue)
    }
    self.received = received
  }
  if submitted > self.submitted {
    let charged = if self.uncertain {
      @local.mark_installed_effect_operation_transfer_uncertain(
        self.operation,
        submitted - self.submitted,
      )
    } else {
      @local.charge_installed_effect_operation(
        self.operation,
        submitted - self.submitted,
      )
    }
    if charged is Err(issue) {
      return Err(issue)
    }
    self.submitted = submitted
  }
  Ok(())
}

///|
fn NativeDirectFileWrite::close(
  self : Self,
) -> Bool raise NativeLocalFileEffectTargetIssue {
  if self.child is Some(child) {
    let (received, submitted) = child.byte_counts()
    let accounted = self.account_transfer(received, submitted, self.uncertain)
    match child.close() {
      Err(issue) => raise Physical(issue)
      Ok(false) => return false
      Ok(true) => ()
    }
    accounted.effect_target_managed()
    self.child = None
  }
  self.ack = None
  @local.retire_installed_effect_operation(self.operation, true).effect_target_managed()
}

///|
fn NativeLocalFileEffectWork::direct_file_predecessor(
  self : Self,
  row : NativeLocalSavedEffectFileRow,
) -> @row_file.NativeRelationFileReplacementAck? {
  let selected = row._retained_row_binding._retained_selection
  let mut previous = None
  for write in self.direct_writes {
    if write.ack is Some(ack) {
      let prior = ack.selection()
      if prior.directory == selected.directory && prior.name == selected.name {
        previous = Some(ack)
      }
    }
  }
  previous
}

///|
/// A physical gate requires the exact acknowledged dispatch and the live
/// adopted tuple. Returning an ACK never grants a second attempt.
fn[ScopeIssue] NativeLocalFileEffectWork::replace_direct_file_row(
  self : Self,
  journal : NativeLocalJournalCapture,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  row : NativeLocalSavedEffectFileRow,
  write : NativeDirectFileWrite,
  fence : () -> Bool,
) -> Result[
  @row_file.NativeRelationFileReplacementAck,
  NativeLocalSavedEffectAnswerIssue,
] {
  let binding = row._retained_row_binding
  let installation = row._retained_installation
  guard installation.file_replacement_bounds(binding) is Some((initial, _)) else {
    return Err(
      SavedEffectAnswerResume(HostAttestationJournal(CapacityExceeded)),
    )
  }
  let mut refusal : NativeLocalSavedEffectAnswerIssue? = None
  fn retain(issue : NativeLocalSavedEffectAnswerIssue) {
    if refusal is None {
      refusal = Some(issue)
    }
  }
  let physical = write.operation
  let current = () => {
    (ports.execution_current)() &&
    self.read_lifetime.is_live() &&
    @host.client_effect_run_start_current(
      self.first.allowed,
      self.first.definition,
      (ports.clock)(),
    )
  }
  let predecessor = self.direct_file_predecessor(row)
  row.replace_file_in_original_scope(
    predecessor,
    ports.root_primitives,
    task => ports.with_request(journal, task),
    () => {
      guard current() else {
        stop_saved_effect_application_value(
          "LocalOriginalEffectFenceUnavailable",
        )
      }
    },
    (child, bytes) => {
      guard write.child is Some(held) &&
        physical_equal(child, held) &&
        current() &&
        row.file_write_construction(Some(bytes)) is Some((measured, _)) &&
        native_file_effect_capacity_envelope(initial, measured)
        is Some(capacity) &&
        @local.prepare_installed_effect_operation_extent(
          "native.mock.file.write",
          capacity,
          2L * binding.limits.page.max_bytes.to_int64(),
          true,
        )
        is Ok(extent) else {
        retain(
          SavedEffectAnswerResume(HostAttestationJournal(CapacityExceeded)),
        )
        return false
      }
      match @local.begin_installed_effect_operation_input(physical, extent) {
        Ok(_) => current()
        Err(issue) => {
          retain(
            NativeDirectRegisteredRowIssue::DirectRowResource(issue).application_issue(),
          )
          false
        }
      }
    },
    child => {
      write.child = Some(child)
      if @local.start_installed_effect_operation(physical) is Err(issue) {
        retain(
          NativeDirectRegisteredRowIssue::DirectRowResource(issue).application_issue(),
        )
        stop_saved_effect_application_value(
          "LocalOriginalEffectEntryUnavailable",
        )
      }
    },
    () => {
      if !fence() {
        retain(
          SavedEffectAnswerResume(HostAttestationJournal(AuthorizationDenied)),
        )
        stop_saved_effect_application_value(
          "LocalOriginalEffectFenceUnavailable",
        )
      }
    },
    (received, submitted, uncertain) => {
      if write.account_transfer(received, submitted, uncertain) is Err(issue) {
        retain(
          NativeDirectRegisteredRowIssue::DirectRowResource(issue).application_issue(),
        )
        stop_saved_effect_application_value(
          "LocalOriginalEffectTransferUnavailable",
        )
      }
    },
    ack => write.ack = Some(ack),
    () => write.child = None,
    issue => retain(SavedEffectAnswerApplication(issue)),
  ) catch {
    _ =>
      return Err(
        refusal.unwrap_or(SavedEffectAnswerAdoption(TransactionUnknown)),
      )
  }
  guard write.ack is Some(ack) && write.child is None else {
    return Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
  Ok(ack)
}

///|
/// Use the same ordered claims, first-start fence and protected publication
/// as registered writes. A file has no credential grant or HTTP response.
fn[ScopeIssue] NativeLocalFileEffectWork::apply_direct_file_rows(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  rows : Array[NativeLocalSavedEffectFileRow],
  prepared : NativeDirectEffectPrepared,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
) -> NativeDirectEffectPrepared raise NativeDirectRegisteredApplicationStop {
  let changed = NativeDirectRegisteredApplicationStop::DirectRegisteredApplication(
    SavedEffectAnswerResume(HostAttestationJournal(CustodyLost)),
  )
  let capacity = NativeDirectRegisteredApplicationStop::DirectRegisteredApplication(
    SavedEffectAnswerResume(HostAttestationJournal(CapacityExceeded)),
  )
  guard journal.opening is JournalAcquired(host) &&
    self.source_start is Some(first) &&
    physical_equal(first.journal, host.journal) &&
    first._retained_physical_start_revision is Some(revision) &&
    prepared.ledger.matches_first_start(
      first.request,
      first.definition_cid,
      revision,
    ) else {
    raise changed
  }
  let application = prepared.application
  let preview = prepared.original.preview_identity
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  let account = application.account_cid
  let context = @host.client_request_authority_scope_cid(first.request)
  let fund = (bytes, nodes, depth) => {
    journal.fund_direct_effect_journal_encoding(bytes, nodes, depth)
  }
  let observe = () => {
    if current() {
      Ok(())
    } else {
      Err(NativeClientRunJournalIssue::ForeignRun)
    }
  }
  let mut ledger = prepared.ledger
  for index, row in rows {
    let member_index = row._retained_member_index
    let ordinal = row._retained_row_ordinal
    let claim = application.claims[index]
    let (connection, resource) = row.file_write_subject()
    let authorize = capture => {
      observe().bind(_ => {
        policy.allow_direct_effect_in_original_read(
          capture,
          first.request,
          preview_cid,
          account,
          connection,
          resource,
        )
      })
    }
    if authorize(journal) is Err(issue) {
      raise DirectRegisteredApplication(
        SavedEffectAnswerResume(HostAttestationJournal(issue)),
      )
    }
    let (active, dispatch) = match ledger.prepare_dispatch([claim], fund) {
      Ok(AppendEffectDispatchBatch(active, [dispatch], _)) => (active, dispatch)
      Err(EffectDispatchCapacity) => raise capacity
      _ => raise changed
    }
    let limits = @host.client_effect_receipt_wire_limits()
    guard fund(limits.max_wire_bytes, limits.max_nodes, limits.max_depth)
      is Ok(_) else {
      raise capacity
    }
    guard @publication.prepare_effect_file_operation(
        preview,
        member_index,
        ordinal,
        row._retained_installation.binding,
        row.target_cid,
        row.request_cid,
        dispatch.cid,
        context,
        FileAccountAllow(account),
        row.version,
      )
      is Ok(operation) else {
      raise changed
    }
    let physical = match
      @local.borrow_installed_effect_operation(
        run,
        self._retained_prepared,
        first.request,
        self._retained_plan,
        member_index,
        true,
        1,
        ordinal,
        "native.mock.file.write",
      ) {
      Ok(value) => value
      Err(issue) =>
        raise DirectRegisteredApplication(
          NativeDirectRegisteredRowIssue::DirectRowResource(issue).application_issue(),
        )
    }
    let write : NativeDirectFileWrite = {
      operation: physical,
      child: None,
      ack: None,
      received: 0L,
      submitted: 0L,
      uncertain: false,
    }
    self.direct_writes.push(write)
    if journal.commit_direct_effect_journal_write(active.write, () => {
        authorize(journal)
      })
      is Err(issue) {
      raise DirectRegisteredApplication(SavedEffectAnswerResume(issue))
    }
    let observed = self.replace_direct_file_row(journal, ports, row, write, () => {
      journal.matches_direct_effect_owned_plan(first, active.write, authorize)
    })
    let ack = match observed {
      Ok(value) => value
      Err(issue) => {
        let unknown : Result[
          @host.ClientDirectEffectLedgerPlan?,
          @host.ClientEffectDispatchWriteIssue[Unit],
        ] = active.prepare_unknown([dispatch], fund)
        if unknown is Ok(Some(next)) {
          if journal.commit_direct_effect_journal_write(next.write, observe)
            is Err(failure) {
            raise DirectRegisteredApplication(SavedEffectAnswerResume(failure))
          }
        }
        raise DirectRegisteredApplication(issue)
      }
    }
    let response = match
      native_effect_file_response(
        preview,
        member_index,
        ordinal,
        dispatch.cid,
        operation,
        ack,
        row.outcome_template,
        @host.CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
      ) {
      Ok(value) => value
      Err(issue) =>
        raise DirectRegisteredApplication(
          SavedEffectAnswerResume(HostAttestationJournal(issue)),
        )
    }
    let settled = match
      active.prepare_file_outcome(
        preview,
        member_index,
        ordinal,
        claim,
        dispatch,
        response,
        ack.replacement(),
        fund,
      ) {
      Ok(value) => value
      Err(EffectDispatchCapacity) => raise capacity
      Err(_) => raise changed
    }
    if confirm_native_effect_response_commit(
        store,
        host.database,
        journal.commit_direct_effect_journal_write(settled.write, observe),
        Some(settled.write),
      )
      is Err(issue) {
      raise DirectRegisteredApplication(SavedEffectAnswerResume(issue))
    }
    ledger = settled
  }
  { ..prepared, ledger, }
}

///|
/// Data borrowed from an installed, checked acquisition. The physical
/// operation supplies its own projection, with no authority decision.
priv struct NativeLocalEffectReadBinding {
  source : @host.ClientSourceAcquisitionOriginal
  physical : Json
  physical_policy : Json
  physical_tuple : @authorization.AccessTuple
  account_tuple : @authorization.AccessTuple
}

///|
fn NativeLocalEffectReadBinding::prepare(
  self : Self,
  first : NativeLocalEffectCompilation,
  occurrences : @host.ClientDirectAcquisitionOccurrences,
  decision : @strategy_view.SourceDecision,
  slot : Int32,
) -> Result[@host.ClientEffectSourceReadOccurrence, NativeClientRunJournalIssue] {
  @host.prepare_client_effect_source_read_occurrence(
    first.request,
    first.allowed,
    first.definition,
    occurrences,
    decision,
    slot,
    self.source,
    self.physical_tuple,
    self.physical,
    self.physical_policy,
    self.account_tuple,
  ).map_err(issue => {
    match issue {
      CapacityExceeded => CapacityExceeded
      _ => ForeignRun
    }
  })
}

///|
fn native_effect_read_physical_cid(value : Json) -> String? {
  let limits = native_checkpoint_limits()
  Some(
    @canonical.cid_value(
      @canonical.from_json(
        value,
        limits.max_nodes,
        limits.max_depth,
        limits.max_wire_bytes,
        data_keys=true,
      ),
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ),
  ) catch {
    _ => None
  }
}

///|
fn NativeLocalEffectBorrowedQuery::capture_read_binding(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
  occurrence : NativeEffectInputOccurrence,
  principal : String,
  connection : String,
) -> Result[NativeLocalEffectReadBinding, NativeClientRunJournalIssue] {
  guard self.slot == occurrence.slot &&
    self.selection.val is Some((capacity, selected, _)) &&
    @local.prepared_installed_effect_managed_query_requirement(plan, self.slot)
    is Ok(requirement) &&
    physical_equal(requirement, selected.original.requirement()) &&
    selected.original.matches_query_capacity(capacity) else {
    return Err(ForeignRun)
  }
  let installation = selected.installation
  let (physical_connection, resource, physical, physical_policy) = (installation.engine.read_review_binding)(
    installation.source,
    selected.receive,
    selected.planning,
  )
  let account_tuple : @authorization.AccessTuple = {
    principal,
    connection,
    resource: self.source_ref,
    operation: "read",
  }
  let physical_tuple = {
    ..account_tuple,
    connection: physical_connection,
    resource,
  }
  guard native_effect_read_physical_cid(physical) is Some(cid) &&
    configured_resident_source_acquisition_original(
      requirement,
      occurrence.coordinates,
      installation,
      physical_tuple,
    )
    is Some(source) else {
    return Err(ForeignRun)
  }
  Ok({
    source: { ..source, physical_binding_cid: cid, },
    physical,
    physical_policy,
    account_tuple,
    physical_tuple,
  })
}

///|
fn native_effect_row_read_binding(
  plan : @local.ClientInstalledEffectManagedPlan,
  occurrence : NativeEffectInputOccurrence,
  profile : NativeLocalSiteProfile,
  principal : String,
) -> Result[NativeLocalEffectReadBinding, NativeClientRunJournalIssue] {
  let facts = occurrence.facts
  let slot = occurrence.slot
  let declaration = profile.declaration
  guard @rows.row_declaration_view(declaration, facts.source_ref) is Some(view) &&
    view.view_cid == facts.source_view_contract_cid else {
    return Err(ForeignRun)
  }
  let (resource, fields, selections, whole) : (
    String,
    Array[String],
    FixedArray[String],
    Bool,
  ) = match @local.prepared_installed_effect_managed_whole_source(plan, slot) {
    Ok((_, read, _)) => {
      let (resource, fields) = @rows.row_input_acquisition_target(read)
      let program = @rows.row_input_program(read)
      (
        resource,
        fields,
        [
          @context.program_identity_definition_cid(program),
          @context.program_identity_parameter_values_cid(program),
        ],
        true,
      )
    }
    Err(_) => {
      guard @local.prepared_installed_effect_managed_source(plan, slot)
        is Ok((_, requirement, _, _)) &&
        @rows.row_source_target(declaration, requirement)
        is Ok((resource, fields)) else {
        return Err(ForeignRun)
      }
      (resource, fields, source_query_selection(requirement), false)
    }
  }
  guard resource == view.resource else { return Err(ForeignRun) }
  let tuple : @authorization.AccessTuple = {
    principal,
    connection: profile.connection,
    resource,
    operation: "read",
  }
  let installation = profile.installation
    .map(original => {
      let (name, body) = original.original_configuration()
      { "name": Json(name), "cid": Json("sha256:" + @sha.hex(body)) }
    })
    .unwrap_or({
      "name": Json(declaration.connector_registration),
      "cid": Json(declaration.manifest_entry_cid),
    })
  let physical : Json = {
    "resource": Json(resource),
    "fields": Json::array(fields.map(Json::string)),
    "catalogCid": Json(declaration.catalog_cid),
    "installation": installation,
    "file": profile.file_geometry.map_or(Json::null(), file => {
      let (directory, name) = file.locator
      { "directory": Json(directory), "name": Json(name) }
    }),
  }
  guard native_effect_read_physical_cid(physical) is Some(physical_cid) &&
    source_acquisition_original(
      facts,
      occurrence.coordinates,
      tuple,
      selections,
      physical_cid,
      declaration.connector_id,
      declaration.connector_registration,
      declaration.connector_version,
      declaration.manifest_entry_cid,
      whole_input=whole,
    )
    is Some(source) else {
    return Err(ForeignRun)
  }
  let bounds = profile.input_limits
  let physical_policy : Json = {
    "transportLimits": {
      "maxRows": Json(bounds.max_rows),
      "maxColumns": Json(bounds.wire.max_columns),
      "maxTransportBytes": Json(bounds.wire.max_bytes),
    },
    "acquisitionPlanning": Json::null(),
  }
  Ok({
    source,
    physical,
    physical_policy,
    physical_tuple: tuple,
    account_tuple: tuple,
  })
}

///|
// Use the original adopted input at the checked Direct slot. This also
// serves resumed and independently ready tasks whose slots are not a prefix.
fn NativeLocalFileEffectWork::source_at(
  self : Self,
  slot : Int32,
) -> NativeRegisteredEffectInput? {
  guard self.acquisition.bound_inputs is Some(inputs) &&
    physical_equal(inputs.prepared, self._retained_prepared) &&
    inputs.ordered.get(slot) is Some((source, _)) else {
    return None
  }
  let original_slot = match source {
    ResidentQuery(query) => query.slot
    DeclaredFile(file) => file._retained_slot
    SiteRows(row) => row.slot
  }
  if original_slot == slot {
    Some(source)
  } else {
    None
  }
}

///|
fn NativeLocalFileEffectWork::prepare_source_read_occurrence(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  slot : Int32,
) -> Result[@host.ClientEffectSourceReadOccurrence, NativeClientRunJournalIssue] {
  let first = self.first
  let plan = self._retained_plan
  guard @local.prepared_installed_effect_source_occurrences(
      plan,
      first.materials.prepared,
      first.request,
    )
    is Ok(Some(direct)) &&
    @local.prepared_installed_effect_source_decisions(
      plan,
      first.materials.prepared,
      first.request,
    )
    is Ok(Some(decisions)) &&
    decisions.direct(slot) is Ok(decision) &&
    decision.direct_opening_task() is Some(task) &&
    self.source_at(slot) is Some(selected) else {
    return Err(ForeignRun)
  }
  let subject = @checked.source_execution_subject(decision.original)
  guard @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
    return Err(ForeignRun)
  }
  let occurrence = {
    slot,
    coordinates: (subject.stage, subject.input, task),
    subject,
    facts,
  }

  let (principal, connection) = policy.subjects()
  let projected = match selected {
    ResidentQuery(query) =>
      query.capture_read_binding(plan, occurrence, principal, connection)
    DeclaredFile(file) =>
      native_effect_row_read_binding(
        plan,
        occurrence,
        file._retained_profile,
        principal,
      )
    SiteRows(site) =>
      native_effect_row_read_binding(plan, occurrence, site.profile, principal)
  }
  projected.bind(binding => binding.prepare(first, direct, decision, slot))
}

///|
priv struct NativeEffectSourceReviewBodies {
  update : @host.ClientSourceReviewProgressUpdate
  bodies : Array[(Int32, @publication_store.NativeModelWaitingSourceCapture)]
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_source_review_bodies(
  self : Self,
  capture : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  decisions : @strategy_view.BoundSourceDecisions,
  progress : @host.ClientEffectSourceReadProgress,
  started : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> (@host.ClientEffectSourceReadProgress, NativeEffectSourceReviewBodies?) raise Error {
  let bodies = []
  let cids = []
  for ordinal, entry in progress.inventory.occurrences() {
    let (address, position) = entry
    guard position is ReceivedWithoutBody else { continue }
    guard decisions.at(ordinal) is Some(decision) &&
      decision.occurrence_address() == address &&
      decision.direct_read_index() is Some(slot) &&
      decisions.direct_entry(slot) is Ok((bound_ordinal, bound)) &&
      bound_ordinal == ordinal &&
      physical_equal(decision, bound) &&
      self.source_at(slot) is Some(input) &&
      self.acquisition.direct_receipts.get(slot)
      is Some(LiveEffectSource(rows, source_original, completed)) &&
      @local.installed_effect_source_acquisition_ledger(
        run,
        self._retained_prepared,
        self.first.request,
      )
      is Ok(ledger) else {
      raise NativeLocalDirectFileEffectIssue::Journal(Journal(CustodyLost))
    }
    let captured = self.seal_received_effect_source(
      capture,
      run,
      ledger,
      { decisions, ordinal, slot, input, },
      rows,
      source_original,
      started,
      completed,
      ports,
    )
    bodies.push((ordinal, captured))
    cids.push((address, captured.cid))
  }
  let (fund, _) = capture.model_review_funding()
  match
    progress.retain_review_bodies(
      cids,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
    ) {
    Ok((next, update)) => (next, update.map(update => { update, bodies, }))
    Err(issue) =>
      raise NativeLocalDirectFileEffectIssue::Journal(
        Journal(native_source_progress_issue(issue)),
      )
  }
}

///|
/// Save the selected review in the existing Run Write. An earlier signed
/// question can be archived here while its original Source stays unopened.
fn[ScopeIssue] NativeLocalFileEffectWork::save_waiting_source_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  start : NativeClientWorkFirstStart,
  store : @publication_store.Store,
  namespace_id : String,
  submission_cid : String,
  decisions : @strategy_view.BoundSourceDecisions,
  slot : Int32,
  started : String,
  run : @local.ClientInstalledManagedRun,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
) -> Unit raise Error {
  let request = self.first.request
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  guard current() &&
    start.request == request &&
    policy.effect_commit_account_in_original_read(capture, request)
    is Some(account) else {
    raise denied
  }
  let limits = native_checkpoint_limits()
  guard capture.prepare_model_entry_construction(
      Some(limits.max_wire_bytes),
      nodes=limits.max_nodes,
      depth=limits.max_depth,
      additional=Some(
        (limits.max_wire_bytes, limits.max_nodes, limits.max_depth),
      ),
    )
    is Ok(_) else {
    raise NativeLocalDirectFileEffectIssue::Host(InsufficientCapacity)
  }
  let selected = match self.prepare_source_read_occurrence(policy, slot) {
    Ok(value) => value
    Err(issue) =>
      raise NativeLocalDirectFileEffectIssue::Journal(Journal(issue))
  }
  let progress = capture.read_original_source_review_progress(
    FirstValuesStart(start),
    decisions,
  )
  let (progress, bodies) = match start.target_claim() {
    Some(prior) if !prior.entered && prior.review.source_occurrence() is Some(_) => {
      let (next, update) = capture.retain_pending_source_answer(progress, prior)
      (next, Some({ update, bodies: [], }))
    }
    _ =>
      self.prepare_source_review_bodies(
        capture, run, decisions, progress, started, ports,
      )
  }
  let interval = self.acquisition.latest_receipt().map(at => (started, at))
  guard @host.issue_client_effect_source_read_continuation(
      selected, submission_cid, progress, interval,
    )
    is Ok(continuation) &&
    selected.review(account.configuration_cid(), continuation) is Ok(review) else {
    raise denied
  }
  self.save_waiting_read_review(
    capture,
    policy,
    start,
    store,
    namespace_id,
    review,
    account,
    current,
    ports.clock,
    source_bodies=bodies,
  )
}

///|
/// Select the original checked Source from current adoption without opening
/// it. A signing read cannot lend the physical acquisition.
fn NativeLocalJournalCapture::source_signing_tuple(
  self : Self,
  principal : String,
  connection : String,
  selected : @host.ClientEffectSourceSigningBinding,
) -> @authorization.AccessTuple? {
  guard self.original_host() is Some(host) &&
    host.session.source_originals is Some(sources) &&
    self.read_adopted_source_material(sources, principal, false) is Ok(_) else {
    return None
  }
  let (position, _) = sources.input_position(
    selected.source_ref,
    selected.source_contract_cid,
    None,
  )
  if position is Selected(_, source) {
    let (name, body) = source.original_configuration()
    guard name == selected.registration &&
      "sha256:" + @sha.hex(body) == selected.binding_cid else {
      return None
    }
    return Some({
      principal,
      connection,
      resource: selected.source_ref,
      operation: "read",
    })
  }
  guard sources.row_read_bindings is Some(bindings) &&
    bindings.get(selected.source_ref) is Some(binding) &&
    (match binding {
      FileView(_, _, cid, _) | SiteView(_, cid, _) =>
        cid == selected.source_contract_cid
    }) else {
    return None
  }
  Some({
    principal,
    connection: selected.physical_connection,
    resource: selected.physical_resource,
    operation: "read",
  })
}

///|
fn NativeLocalJournalCapture::read_review_answerer_current(
  self : Self,
  connection : String,
  review : @host.ClientEffectReadReview,
  reviewer : @checkpoint.ReviewerAuthority,
) -> Bool {
  let principal = review.tuple.principal
  match review.source_reference() {
    Some(reference) =>
      self.installed_source_answering_authorities(
        principal, connection, reference,
      )
      is Some(allowed) &&
      allowed.contains(reviewer.reviewer_id)
    None =>
      self.effect_decision_answerer(principal) == Some(reviewer.reviewer_id)
  }
}

///|
fn read_effect_source_progress(
  capture : NativeLocalJournalCapture,
  source_progress : String?,
  decisions : @strategy_view.BoundSourceDecisions,
) -> Result[@host.ClientEffectSourceReadProgress, NativeLocalAdoptionIssue] {
  guard source_progress is Some(wire) else { return Err(Journal(CustodyLost)) }
  let (fund, _) = capture.model_review_funding()
  @host.read_client_effect_source_read_progress(
    wire,
    decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
  ).map_err(issue => Journal(native_source_progress_issue(issue)))
}

///|
fn NativeLocalJournalCapture::retain_pending_source_answer(
  self : Self,
  progress : @host.ClientEffectSourceReadProgress,
  claim : NativeLocalTargetReadClaim,
) -> (
  @host.ClientEffectSourceReadProgress,
  @host.ClientSourceReviewProgressUpdate,
) raise NativeLocalDirectFileEffectIssue {
  guard !claim.entered && claim.current_before_commit() else {
    raise Authority(AuthorizationDenied)
  }
  let (fund, _) = self.model_review_funding()
  match
    progress.retain_pending_review_answer(
      claim.review,
      claim.lease.checkpoint_cid,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
    ) {
    Ok(value) => value
    Err(issue) => raise Journal(Journal(native_source_progress_issue(issue)))
  }
}

///|
fn NativeLocalJournalCapture::read_original_source_review_progress(
  self : Self,
  start : NativeValuesWorkStart,
  decisions : @strategy_view.BoundSourceDecisions,
) -> @host.ClientEffectSourceReadProgress raise NativeLocalDirectFileEffectIssue {
  let request = start.request()
  match
    self.with_original_journal_queries((host, queries) => {
      let reads = queries.access()
      queries.with_original_journal_snapshot(reads, () => {
        guard physical_equal(start.journal(), host.journal) &&
          host.journal.retained(request, reads=Some(reads))
          is Ok(Some(original)) &&
          !original.cancellation_requested() else {
          return Err(Journal(CustodyLost))
        }
        let owns = match start {
          FirstValuesStart(first) =>
            original.revision == first.observed_revision &&
            first.matches_original_claim(original)
          ResumedModelValuesStart(resumed) =>
            original.publication_binding == Some(resumed.binding) &&
            resumed.owner.permits_effect_progress(original, (resumed.clock)())
          ResumedTargetReadValuesStart(_) => false
        }
        guard owns else { return Err(Journal(CustodyLost)) }
        read_effect_source_progress(self, original.source_progress, decisions)
      })
    }) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
}

///|
fn NativeLocalFileEffectWork::read_parked_source_approval(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  namespace_id : String,
  policy : NativeLocalRunPolicyBinding,
  approval : @host.ClientRunSourceReadApproval,
  slot : Int32,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
  current : () -> Bool,
  clock : () -> String,
) -> NativeLocalParkedSourceReadGrant raise NativeLocalDirectFileEffectIssue {
  let request = self.first.request
  guard current() &&
    policy.effect_commit_account_in_original_read(capture, request)
    is Some(account) &&
    self.prepare_source_read_occurrence(policy, slot) is Ok(occurrence) else {
    raise Authority(AuthorizationDenied)
  }
  let (closed, review, scope) = match
    capture.read_preflight_answer(
      store,
      namespace_id,
      request,
      approval.checkpoint_id,
      (closed, continuation, wire) => {
        occurrence
        .restore_parked_review(
          approval,
          self.first.materials,
          closed,
          continuation,
          wire,
        )
        .to_option()
      },
    ) {
    Ok(Some(value)) => value
    Ok(None) => raise Journal(Journal(CustodyLost))
    Err(issue) => raise Journal(issue)
  }
  guard closed.checkpoint.effect_authorization
    is Some({ authorities: [reviewer], .. }) else {
    raise Journal(Journal(CustodyLost))
  }
  let still_current = () => {
    current() &&
    policy.effect_commit_account_in_original_read(capture, request)
    is Some(fresh) &&
    fresh.configuration_cid() == review.configuration_cid &&
    capture.read_review_answerer_current(policy.connection, review, reviewer) &&
    review.decision(fresh, reviewer.reviewer_id) is Ok(_)
  }
  let (verification, permit) = match
    capture.authenticate_read_approval(
      request,
      review,
      policy.connection,
      account,
      closed.checkpoint,
      scope,
      clock(),
      still_current,
      answer_origin~,
    ) {
    Ok(value) => value
    Err(issue) => raise Journal(issue)
  }
  if verification.verify_approval(closed.checkpoint.resume_intent_id)
    is Err(issue) {
    raise Journal(issue)
  }
  let grant : NativeLocalParkedSourceReadGrant = {
    approval,
    permit,
    proof: ArchivedSourceApproval(verification),
    tuple: review.tuple,
    clock,
  }
  guard grant.current(account, review.tuple) else {
    raise Authority(AuthorizationDenied)
  }
  grant
}

///|
fn NativeLocalFileEffectWork::read_source_review_receipts(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  start : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  current : () -> Bool,
) -> Result[
  (@strategy_view.BoundSourceDecisions, NativeModelSourceInventory),
  NativeLocalAdoptionIssue,
] {
  guard current() &&
    !claim.entered &&
    claim.current_before_commit() &&
    claim.review.source_continuation() is Some(continuation) &&
    @local.prepared_installed_effect_source_decisions(
      self._retained_plan,
      self._retained_prepared,
      self.first.request,
    )
    is Ok(Some(decisions)) else {
    return Err(Journal(AuthorizationDenied))
  }
  capture.with_original_journal_queries((host, queries) => {
    let access = queries.operation_access()
    queries.with_original_journal_snapshot(access.reads, () => {
      guard host.journal.retained(self.first.request, reads=Some(access.reads))
        is Ok(Some(run)) &&
        claim.owns_wait(run) &&
        run.revision == start.observed_revision else {
        return Err(Journal(CustodyLost))
      }
      let progress = match
        read_effect_source_progress(capture, run.source_progress, decisions) {
        Ok(value) if continuation.matches_source_progress(value.inventory) =>
          value.inventory
        Ok(_) => return Err(Journal(CustodyLost))
        Err(issue) => return Err(issue)
      }
      let key = match native_content_evidence_key(host, access.reads) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      with_saved_model_read(store, access.publication_read, read => {
        read_native_run_source_bodies(
          read,
          run.definition,
          progress,
          capture.crypto,
          key,
          bytes => capture.fund_saved_result_read_metadata(bytes, bytes),
        ).map(inventory => (decisions, inventory))
      }).map_err(issue => Journal(issue))
    })
  })
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::restore_source_review_receipts(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  start : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  run : @local.ClientInstalledManagedRun,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
) -> String? raise Error {
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  guard claim.review.source_continuation() is Some(continuation) &&
    self.acquisition.restored_lookup is None &&
    self.acquisition.direct_receipts.is_empty() else {
    raise denied
  }
  let (decisions, inventory) = match
    self.read_source_review_receipts(capture, store, start, claim, current) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
  if inventory.received.is_empty() {
    guard continuation.interval is None else { raise denied }
    return None
  }
  let prepared = self._retained_prepared
  let request = self.first.request
  let plan = self._retained_plan
  let definition_cid = @publication.publication_contract_identity(
    self.first.definition,
  )
  guard continuation.interval is Some((started, completed)) &&
    @local.prepared_installed_effect_source_occurrences(plan, prepared, request)
    is Ok(Some(direct)) &&
    @local.installed_effect_source_acquisition_ledger(run, prepared, request)
    is Ok(ledger) else {
    raise denied
  }
  let listings : NativeLocalListingOrigins = {
    project: self.acquisition.bound_inputs.bind(inputs => {
      inputs.project_listings
    }),
    declared: Some(
      self.first._retained_sources.filter_map(file => {
        match file._retained_reader {
          Files(original, _) => Some(original)
          Rows(_) => None
        }
      }),
    ),
  }
  ports.with_request(capture, () => {
    let live = () => {
      self.read_lifetime.is_live() &&
      (ports.execution_current)() &&
      (claim.clock)() < claim.lease.acknowledged_expiry_ms
    }
    let mut latest_completed = started
    for saved in inventory.received {
      guard live() &&
        decisions.at(saved.ordinal) is Some(decision) &&
        decision.occurrence_address() == saved.source.address else {
        raise denied
      }
      guard decision.direct_read_index() is Some(index) else {
        guard self.acquisition.restored_lookup is None &&
          self.keyed_file is Some(original) &&
          physical_equal(
            @host.client_keyed_acquisition_check(original.site.acquisition),
            decision.original,
          ) else {
          raise denied
        }
        self.acquisition.restored_lookup = Some(saved)
        continue
      }
      guard self.source_at(index) is Some(selected) &&
        @host.client_direct_acquisition_occurrence_at(direct, index)
        is Some((_, _, task)) else {
        raise denied
      }
      let binding = definition_cid + "/" + index.to_string()
      match
        restore_effect_source_capture(
          saved.body,
          binding,
          task,
          index,
          selected.source_read_declaration(),
          run,
          plan,
          request,
          ledger,
          live,
          listings,
        ) {
        Ok(receipt) => {
          self.acquisition.direct_receipts[index] = RestoredEffectSource(
            receipt,
          )
          self.acquisition.site_returns.push(() => {
            @local.close_accounted_client_source_capture(
              receipt.capture,
              quantum=@local.whole_file_current_work(),
            )
          })
          guard receipt.started == started &&
            @publication.trusted_clock_not_before(
              Some(started),
              receipt.completed,
            ) &&
            @publication.trusted_clock_not_before(
              Some(receipt.completed),
              completed,
            ) else {
            raise denied
          }
          if receipt.completed > latest_completed {
            latest_completed = receipt.completed
          }
        }
        Err(issue) =>
          raise NativeLocalDirectFileEffectIssue::SourceCapture(issue)
      }
    }
    guard latest_completed == completed else { raise denied }
  })
  guard current() && claim.current_before_commit() else { raise denied }
  Some(started)
}

///|
/// Restrict the live signed grant to the selected acquisition occurrence.
/// A later use of the same Source tuple must still pass its own decision.
fn NativeLocalValuesOriginalAccess::for_effect_source(
  self : Self,
  start : NativeValuesWorkStart,
  slot : Int32,
  reference : String,
) -> Self {
  guard !(self.source_read_grant is ParkedSourceReadGrant(_)) &&
    start is FirstValuesStart(start) &&
    start.request == self.request &&
    start.target_claim() is Some(owner) &&
    owner.review.source_occurrence() is Some(occurrence) &&
    occurrence.ordinal() == slot &&
    occurrence.source_ref() == reference else {
    return self
  }
  {
    ..self,
    source_read_grant: SignedSourceReadGrant({
      occurrence,
      permit: owner.permit,
      owner,
    }),
  }
}

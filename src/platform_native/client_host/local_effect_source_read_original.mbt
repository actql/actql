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
  slot : Int32,
) -> Result[@host.ClientEffectSourceReadOccurrence, NativeClientRunJournalIssue] {
  @host.prepare_client_effect_source_read_occurrence(
    first.request,
    first.allowed,
    first.definition,
    occurrences,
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
priv struct NativeEffectSourceOrder {
  mut file : Int32
  mut site : Int32
  mut query : Int32
}

///|
fn NativeEffectSourceOrder::new() -> Self {
  { file: 0, site: 0, query: 0, }
}

///|
fn NativeLocalFileEffectWork::source_at(
  self : Self,
  order : NativeEffectSourceOrder,
  slot : Int32,
) -> NativeRegisteredEffectInput? {
  if self.acquisition.catalog_queries.get(order.query) is Some(query) &&
    query.slot == slot {
    order.query += 1
    return Some(ResidentQuery(query))
  }
  if self.first._retained_sources.get(order.file) is Some(file) &&
    file._retained_slot == slot {
    order.file += 1
    return Some(DeclaredFile(file))
  }
  if self.acquisition.registered_site is Some(site) &&
    site.sources.get(order.site) is Some(source) &&
    source.slot == slot {
    order.site += 1
    return Some(SiteRows(source))
  }
  None
}

///|
fn NativeLocalFileEffectWork::prepare_source_read_occurrences(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
) -> Result[
  Array[@host.ClientEffectSourceReadOccurrence],
  NativeClientRunJournalIssue,
] {
  let first = self.first
  let plan = self._retained_plan
  guard @local.prepared_installed_effect_source_occurrences(
      plan,
      first.materials.prepared,
      first.request,
    )
    is Ok(Some(direct)) else {
    return Err(ForeignRun)
  }
  let (principal, connection) = policy.subjects()
  let count = @host.client_direct_acquisition_occurrence_count(direct)
  let order = NativeEffectSourceOrder::new()
  let prepared = Array(capacity=count)
  for slot in 0..<count {
    guard native_effect_input_occurrence(direct, slot) is Some(occurrence) &&
      self.source_at(order, slot) is Some(selected) else {
      return Err(ForeignRun)
    }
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
        native_effect_row_read_binding(
          plan,
          occurrence,
          site.profile,
          principal,
        )
    }
    match projected.bind(binding => binding.prepare(first, direct, slot)) {
      Ok(original) => prepared.push(original)
      Err(issue) => return Err(issue)
    }
  }
  Ok(prepared)
}

///|
/// The physical coordinator has refused entry of this occurrence, retaining
/// any prior input. Commit its original prefix and Review under one Write.
fn NativeLocalFileEffectWork::save_waiting_source_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  start : NativeClientWorkFirstStart,
  store : @publication_store.Store,
  namespace_id : String,
  submission_cid : String,
  run : @local.ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  slot : Int32,
  started : String,
  completed : String,
  current : () -> Bool,
  clock : () -> String,
) -> Unit raise NativeLocalDirectFileEffectIssue {
  let request = self.first.request
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  let prior_prefix = start
    .target_claim()
    .bind(prior => prior.review.source_prefix())
  let inherited = prior_prefix.map_or(0, prefix => prefix.captures().length())
  let restored = self.acquisition.restored_queries
  let rows = self.acquisition.captured_inputs
  guard current() &&
    start.request == request &&
    start.target_claim().map_or(true, prior => prior.entered) &&
    restored.length() == inherited &&
    rows.length() == self.acquisition.input_originals.length() &&
    inherited + rows.length() == slot &&
    self.direct_sources is None &&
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
    raise Host(InsufficientCapacity)
  }
  let occurrences = match self.prepare_source_read_occurrences(policy) {
    Ok(value) => value
    Err(issue) => raise Journal(Journal(issue))
  }
  guard occurrences.get(slot) is Some(selected) else { raise denied }
  let prepared = self._retained_prepared
  let definition = self.first.definition
  let captures : Array[@publication_store.NativeModelWaitingSourceCapture] = []
  if slot > 0 {
    let graph = @strategy.checked_effect_computation_graph(
      @host.prepared_client_effect_computation_graph(prepared),
    )
    let plan = self._retained_plan
    let held = match
      self.first.collect_file_effect_source_evidence(
        run,
        plan,
        graph,
        rows,
        self.acquisition.input_originals,
        completed,
        held => self.direct_sources = Some(held),
        occurrences.length(),
        restored~,
        restored_limits=self.restored_effect_source_limits(),
      ) {
      Ok(value) => value
      Err(issue) => raise Evidence(issue)
    }
    let domain = @publication.publication_contract_identity(definition)
    for offset, row in rows {
      let index = inherited + offset
      guard @local.installed_effect_managed_source_occurrence(
          run, prepared, request, index,
        )
        is Ok((_, _, task)) else {
        raise denied
      }
      match
        prepare_effect_waiting_source_capture(
          capture,
          run,
          prepared,
          request,
          plan,
          ledger,
          index,
          task,
          row,
          self.acquisition.input_originals[offset],
          held.captures[index],
          domain + "/" + index.to_string(),
          held.observations[index],
          held.logicals[index],
          started,
          completed,
        ) {
        Ok(value) => captures.push(value)
        Err(issue) => raise Review(Persistence(issue))
      }
    }
  }
  let capture_cids = []
  if prior_prefix is Some(prefix) {
    for cid in prefix.captures() {
      capture_cids.push(cid)
    }
  }
  for body in captures {
    capture_cids.push(body.cid)
  }
  let interval = if slot == 0 { None } else { Some((started, completed)) }
  guard @host.issue_client_effect_source_read_continuation(
      occurrences, submission_cid, capture_cids, interval,
    )
    is Ok(prefix) &&
    selected.review(account.configuration_cid(), prefix) is Ok(review) else {
    raise denied
  }
  self.save_waiting_read_review(
    capture, policy, start, store, namespace_id, review, account, captures, current,
    clock,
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
fn NativeLocalFileEffectWork::read_source_review_prefix(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  start : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  count : Int32,
  current : () -> Bool,
) -> Result[Array[Bytes], NativeLocalAdoptionIssue] {
  guard current() && !claim.entered && claim.current_before_commit() else {
    return Err(Journal(AuthorizationDenied))
  }
  capture.with_original_journal_queries((host, queries) => {
    let access = queries.operation_access()
    queries.with_original_journal_snapshot(access.reads, () => {
      guard host.journal.retained(self.first.request, reads=Some(access.reads))
        is Ok(Some(run)) &&
        claim.owns_wait(run) &&
        run.revision == start.observed_revision &&
        run.checkpoint is Some(record) else {
        return Err(Journal(CustodyLost))
      }
      let key = match native_content_evidence_key(host, access.reads) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      access.publication_read
      .with_read(store, reader => {
        let bodies = []
        for index in 0..<count {
          match
            reader.read_effect_waiting_source_capture(
              record.artifact,
              claim.review,
              index,
              capture.crypto,
              key,
              bytes => capture.fund_saved_result_read_metadata(bytes, bytes),
            ) {
            Ok(body) => bodies.push(body)
            Err(issue) => return Err(issue)
          }
        }
        Ok(bodies)
      })
      .map_err(issue => Journal(PublicationObservation(issue)))
    })
  })
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::restore_source_review_prefix(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  start : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  run : @local.ClientInstalledManagedRun,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
) -> (Int32, String?) raise Error {
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  guard claim.review.source_prefix() is Some(prefix) &&
    self.acquisition.restored_queries.is_empty() &&
    self.acquisition.captured_inputs.is_empty() else {
    raise denied
  }
  let count = prefix.captures().length()
  if count == 0 {
    return (0, None)
  }
  let bodies = match
    self.read_source_review_prefix(capture, store, start, claim, count, current) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
  let prepared = self._retained_prepared
  let request = self.first.request
  let plan = self._retained_plan
  let definition_cid = @publication.publication_contract_identity(
    self.first.definition,
  )
  guard prefix.interval is Some((started, completed)) &&
    @local.prepared_installed_effect_source_occurrences(plan, prepared, request)
    is Ok(Some(direct)) &&
    @local.installed_effect_source_acquisition_ledger(run, prepared, request)
    is Ok(ledger) else {
    raise denied
  }
  let listings : NativeLocalListingOrigins = {
    project: None,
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
    let order = NativeEffectSourceOrder::new()
    let mut previous_completed = started
    for index in 0..<count {
      guard live() &&
        self.source_at(order, index) is Some(selected) &&
        @host.client_direct_acquisition_occurrence_at(direct, index)
        is Some((_, _, task)) else {
        raise denied
      }
      let binding = definition_cid + "/" + index.to_string()
      match
        restore_effect_source_capture(
          bodies[index],
          binding,
          task,
          index,
          selected.source_read_declaration(),
          run,
          plan,
          prepared,
          request,
          ledger,
          live,
          listings,
        ) {
        Ok(receipt) => {
          self.acquisition.restored_queries.push(receipt)
          self.acquisition.site_returns.push(() => {
            @local.close_accounted_client_source_capture(
              receipt.capture,
              quantum=@local.whole_file_current_work(),
            )
          })
          guard receipt.started == started &&
            @publication.trusted_clock_not_before(
              Some(previous_completed),
              receipt.completed,
            ) &&
            @publication.trusted_clock_not_before(
              Some(receipt.completed),
              completed,
            ) else {
            raise denied
          }
          previous_completed = receipt.completed
        }
        Err(issue) =>
          raise NativeLocalDirectFileEffectIssue::SourceCapture(issue)
      }
    }
    guard previous_completed == completed else { raise denied }
  })
  guard current() && claim.current_before_commit() else { raise denied }
  (count, Some(started))
}

///|
/// Restrict the live signed grant to the selected acquisition occurrence.
/// A later use of the same Source tuple must still pass its own decision.
fn NativeLocalValuesOriginalAccess::for_effect_source(
  self : Self,
  start : NativeClientWorkFirstStart,
  slot : Int32,
  reference : String,
) -> Self {
  guard start.request == self.request &&
    start.target_claim() is Some(owner) &&
    owner.review.source_prefix() is Some(prefix) &&
    prefix.captures().length() == slot &&
    owner.review.source_occurrence() is Some(occurrence) &&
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

///|
/// Bind the installed content lookup to the same Run, checked listing and
/// adopted Project reader before borrowing the physical content port.
async fn[ScopeIssue] NativeLocalFileEffectWork::capture_keyed_file_in_original_read(
  self : Self,
  selected : NativeLocalEffectKeyedFileOriginal,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  start : NativeClientWorkFirstStart,
  access : NativeLocalRelationOriginalAccess,
  retention : @publication.PublicationContract,
  captured : @strategy.CapturedEffectRunDAG,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let unavailable = NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  let site = selected.site
  let limits = site.limits.page
  let request = self.first.request
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  guard self.lookup_holdings.is_empty() &&
    self.owned_source_evidence() is None &&
    @host.bound_client_keyed_source_port(site.acquisition, graph)
    is Some((ordinal, _, decisions)) &&
    decisions.lookup_left_acquisitions(ordinal) is Some(left) &&
    !left.is_empty() &&
    graph.source_receipt_requires_body(ordinal) is Ok(seal_body) else {
    raise unavailable
  }
  let captures = Array(capacity=left.length())
  let sources = Array(capacity=left.length())
  let mut left_completed = None
  for acquisition in left {
    guard decisions.at(acquisition) is Some(decision) &&
      decision.direct_read_index() is Some(slot) &&
      self.acquisition.direct_receipts.get(slot) is Some(receipt) &&
      receipt.row_input() is Some(row) &&
      @rows.row_captured_input_source(row) is Some(source) else {
      raise unavailable
    }
    let received_at = receipt.completed()
    if left_completed.map_or(true, previous => received_at > previous) {
      left_completed = Some(received_at)
    }
    captures.push(row)
    sources.push(source)
  }
  guard left_completed is Some(direct_completed) else { raise unavailable }
  let access = access.for_keyed_site(site)
  let { publisher, stopped, current, with_response_read, http, } = self.open_original_keyed_site(
    journal,
    operation,
    policy,
    store,
    FirstValuesStart(start),
    access,
    ports.owner_current,
  )
  let yield_turn = async fn() noraise {
    @async.sleep(0)
    current()
  }
  let (lookup, ledger, original) = ports.with_request(journal, () => {
    let prepared = self._retained_prepared
    guard @local.installed_effect_keyed_input_work_limit(run, prepared, request)
      is Ok(work) else {
      raise unavailable
    }
    let lookup = match
      @local.start_installed_effect_keyed_capture_input(
        run,
        prepared,
        request,
        selected.compiled,
        self.first.definition,
        selected.graph,
        site.acquisition,
        captured,
        captures,
        limits.max_nodes,
        limits.max_bytes,
        limits.max_bytes,
        work,
        borrow_managed,
      ) {
      Ok(lookup) => lookup
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.lookup_holdings.push(Ref(Some(lookup)))
    let ledger = match
      @local.installed_effect_source_acquisition_ledger(run, prepared, request) {
      Ok(ledger) => ledger
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    let original = match
      @local.installed_effect_keyed_original(run, prepared, request) {
      Ok(owner) => owner
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    let held = match
      self.first.collect_file_effect_source_evidence(
        run,
        self._retained_plan,
        graph,
        self.acquisition,
        direct_completed,
        evidence => self.acquisition.source_evidence_prefix = Some(evidence),
        left
        .iter()
        .filter_map(acquisition => {
          decisions
          .at(acquisition)
          .bind(decision => decision.direct_read_index())
        }),
        left.length(),
        restored_limits=self.restored_effect_source_limits(),
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Evidence(issue)
    }
    guard held.identities.length() == held.logicals.length() &&
      held.identities.length() == held.observations.length() else {
      raise unavailable
    }
    let bounds = @host.client_standard_effect_computation_limits().effects
    for index, identity in held.identities {
      match
        @host.prepare_client_effect_keyed_generic_source_metadata(
          original,
          lookup,
          identity,
          held.logicals[index],
          held.observations[index],
          retention,
          bounds.max_admission_text_bytes,
          bounds.max_admission_nodes,
          bounds.max_admission_depth,
          retained_source_metadata=held.retained_source_metadata,
          index~,
        ) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
            KeyedSource(issue),
          )
      }
    }
    (lookup, ledger, original)
  })
  let fund = extent => {
    @local.reserve_effect_unit_publication_capacity(
      run,
      self._retained_plan,
      request,
      extent,
    )
    is Ok(_)
  }
  if self.acquisition.restored_lookup is Some(saved) {
    guard saved.ordinal == ordinal &&
      decisions.at(ordinal) is Some(decision) &&
      saved.source.address == decision.occurrence_address() &&
      current() else {
      raise unavailable
    }
    let original : NativeSavedLookupReceipt = {
      lookup,
      request,
      definition: self.first.definition,
      max_depth: @host.client_standard_effect_computation_limits().effects.max_admission_depth,
      store,
      namespace_id: publisher.namespace_id,
      authority: publisher.target_cid,
      receipt: saved,
      direct_completed,
      clock: ports.clock,
    }
    ports.with_request(journal, () => {
      original.restore_effect(current, fund, close => {
        self.acquisition.site_returns.push(close)
      }) catch {
        NativeSavedLookupRefusal::LookupMetadata(issue)
        | NativeSavedLookupRefusal::LookupAssembly(issue) =>
          raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
            KeyedSource(issue),
          )
        NativeSavedLookupRefusal::LookupCapacity =>
          raise NativeLocalDirectFileEffectIssue::Host(InsufficientCapacity)
        _ => raise unavailable
      }
    })
    self.acquisition.restored_lookup = None
  } else {
    let driven = operation.with_original_controlled_work(
      publisher.namespace_id,
      @host.client_request_authority_scope_cid(request),
      start.definition_cid,
      async fn() -> Result[NativeBoundSourceStart, Error] noraise {
        guard current() else {
          return Err(
            NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied),
          )
        }
        let entry = match
          access.enter_source_acquisition(
            FirstValuesStart(start),
            decisions,
            ordinal,
          ) {
          Ok(value) => value
          Err(issue) =>
            return Err(
              NativeLocalDirectFileEffectIssue::Authority(
                OriginalOperation(issue),
              ),
            )
        }
        drive_site_keyed_input(
          site,
          selected.compiled,
          publisher,
          captures.map(@rows.row_captured_input_original_read),
          sources,
          lookup,
          ledger,
          31,
          current,
          http,
          yield_turn,
          close => self.acquisition.site_returns.push(close),
          None,
          with_response_read~,
        )
        .map(_ => entry)
        .map_err(issue => {
          match issue {
            SiteReadFailure(failure) =>
              NativeLocalFileEffectAcquisitionIssue::SiteRefused(failure)
            _ => NativeLocalFileEffectAcquisitionIssue::KeyedSource(issue)
          }
        })
      },
      issue => NativeLocalDirectFileEffectIssue::Store(issue),
      stop=Some(() => stopped.val = true),
    )
    let entry = match driven {
      Ok(entry) if current() => entry
      Ok(_) =>
        raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
      Err(issue) => raise issue
    }
    let capture = ports.with_request(journal, () => {
      guard @host.bind_client_effect_keyed_response_read(
        original, lookup, with_response_read,
      ) else {
        raise unavailable
      }
      let bounds = @host.client_standard_effect_computation_limits().effects
      match
        @host.finish_client_effect_keyed_generic_publication_input(
          original,
          lookup,
          (ports.clock)(),
          bounds.max_admission_text_bytes,
          bounds.max_admission_nodes,
          bounds.max_admission_depth,
        ) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
            KeyedSource(issue),
          )
      }
      guard entry.matches_lookup(lookup, self.first.definition) else {
        raise unavailable
      }
      if !seal_body {
        return None
      }
      let binding = native_lookup_source_receipt_binding(
        self.first.definition,
        entry.ordinal,
      )
      match
        seal_lookup_source_body(
          writer => {
            @host.emit_client_effect_keyed_source_capture(
              lookup, binding, writer,
            )
          },
          (retained, working) => {
            guard @execution.execution_capacity(retained, working)
              is Some(extent) else {
              return false
            }
            fund(extent)
          },
        ) {
        Ok(value) => Some(value)
        Err(issue) =>
          raise NativeLocalDirectFileEffectIssue::Review(Persistence(issue))
      }
    })
    match
      access.save_source_receipt(
        FirstValuesStart(start),
        decisions,
        { entry, capture, },
        store,
      ) {
      Ok(_) => ()
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Authority(issue)
    }
  }
  ports.with_request(journal, () => {
    match
      @local.bind_installed_effect_managed_keyed_source_host(
        run, captured, lookup,
      ) {
      Ok(_) => ()
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
  })
}

///|
/// Complete the Run-wide evidence after the checked tasks have supplied their
/// own inputs. Keep the Lookup's left identities and its original reservation.
fn NativeLocalFileEffectWork::complete_file_source_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  held : NativeLocalFileEffectEvidence,
  completed : String,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  let first = self.first
  let plan = self._retained_plan
  guard @local.prepared_installed_effect_source_occurrences(
      plan,
      self._retained_prepared,
      first.request,
    )
    is Ok(Some(occurrences)) else {
    return Err(Coverage)
  }
  let count = @host.client_direct_acquisition_occurrence_count(occurrences)
  if self.acquisition.direct_receipts.length() != count {
    return Err(Coverage)
  }
  self
  .extend_file_source_evidence(
    run,
    captured,
    held,
    occurrences,
    @strategy.host_task_steps(0, count),
    count,
    completed,
  )
  .bind(_ => held.order_complete_source_evidence(count))
}

///|
/// Add only newly needed Direct receipts on the evidence holder's original
/// reservation. The same operation extends the partial inventory at terminal.
fn NativeLocalFileEffectWork::extend_file_source_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  held : NativeLocalFileEffectEvidence,
  occurrences : @host.ClientDirectAcquisitionOccurrences,
  wanted : Iter[Int32],
  count : Int32,
  completed : String,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let before_count = held.slots.length()
  guard count >= before_count &&
    file_effect_source_evidence_bytes(before_count) is Some(before) &&
    file_effect_source_evidence_bytes(count) is Some(after) &&
    @execution.execution_capacity(after - before, after - before) is Some(extra) else {
    return Err(Coverage)
  }
  let already_retained = held.retained_source_metadata
  try {
    held.grow(extra)
    held.retained += after - before
    for slot in wanted {
      if held.slots.contains(slot) {
        continue
      }
      guard held.slots.length() < count else { return Err(Coverage) }
      self.first.append_file_effect_source_receipt(
        run,
        self._retained_plan,
        graph,
        self.acquisition,
        held,
        occurrences,
        slot,
        completed,
        self.restored_effect_source_limits(),
      )
    }
    guard held.slots.length() == count else { return Err(Coverage) }
    held.retain_source_metadata(already_retained)
    Ok(())
  } catch {
    LocalDirectSourceEvidenceStop(issue) => Err(issue)
  }
}

///|
/// The installed terminal issuer consumes captures in original compact order.
fn NativeLocalFileEffectEvidence::order_complete_source_evidence(
  held : Self,
  count : Int32,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  if held.slots.length() != count {
    return Err(Coverage)
  }
  for slot in 0..<count {
    while held.slots[slot] != slot {
      let target = held.slots[slot]
      guard target >= 0 && target < count && held.slots[target] != target else {
        return Err(Coverage)
      }
      held.captures.swap(slot, target)
      held.identities.swap(slot, target)
      held.logicals.swap(slot, target)
      held.observations.swap(slot, target)
      held.slots.swap(slot, target)
    }
  }
  Ok(())
}

///|
fn NativeLocalFileEffectWork::issue_keyed_file_source_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  lookup : @host.ClientKeyedLookupInput,
  started : String,
  completed : String,
) -> Result[NativeLocalFileEffectEvidence, NativeLocalEffectSourceIdentityIssue] {
  let first = self.first
  let plan = self._retained_plan
  let prepared = self._retained_prepared
  let request = first.request
  guard self.keyed_file is Some(_) &&
    self.acquisition.source_evidence_prefix is Some(held) &&
    held.keyed_publication is None &&
    @local.installed_effect_keyed_original(run, prepared, request)
    is Ok(original) &&
    @host.client_effect_keyed_generic_completed_observation(original, lookup)
    is Some(source_observation) &&
    @canonical.object_field(
      @publication.run_evidence_value_data(source_observation),
      "observed_at",
    )
    is Some(@canonical.String(lookup_completed)) else {
    return Err(Coverage)
  }
  let completed = if lookup_completed > completed {
    lookup_completed
  } else {
    completed
  }
  match self.complete_file_source_evidence(run, captured, held, completed) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match first.retain_original_operation_controls(run, plan) {
    Ok(_) => ()
    Err(issue) => return Err(Installed(issue))
  }
  let bounds = @host.client_standard_effect_computation_limits().effects
  if held.captures.length() > 1 {
    guard @host.prepared_client_effect_publication_data_policy_cid(prepared)
      is Some(policy) else {
      return Err(Coverage)
    }
    return @local.issue_installed_effect_direct_sources_invocation(
        run,
        prepared,
        request,
        plan,
        first.bound,
        captured,
        first.materials.compilation,
        @host.client_effect_allowed_run_admission(first.allowed),
        first.definition,
        held.captures,
        held.identities,
        held.observations,
        held.logicals,
        @host.client_request_authority_scope_cid(request),
        policy,
        started,
        completed,
        bounds.max_admission_text_bytes,
        bounds.max_admission_nodes,
        bounds.max_admission_depth,
        keyed=Some(lookup),
        retained_source_metadata=held.retained_source_metadata,
      )
      .map(publication => {
        let observation = @host.client_effect_direct_sources_publication_observation(
          publication,
        )
        let invocation = @host.client_effect_direct_sources_publication_invocation(
          publication,
        )
        held._retained_publication = Some(publication)
        held.observations.push(source_observation)
        held.keyed_publication = Some((lookup, observation, invocation))
        held
      })
      .map_err(issue => Invocation(issue))
  }
  @local.issue_installed_effect_keyed_invocation(
    run,
    prepared,
    request,
    plan,
    first.bound,
    captured,
    first.materials.compilation,
    @host.client_effect_allowed_run_admission(first.allowed),
    first.definition,
    lookup,
    started,
    completed,
    bounds.max_admission_text_bytes,
    bounds.max_admission_nodes,
    bounds.max_admission_depth,
  )
  .map(pair => {
    held.observations.push(source_observation)
    held.keyed_publication = Some((lookup, pair.0, pair.1))
    held
  })
  .map_err(issue => Invocation(issue))
}

///|
priv struct NativeOriginalKeyedSite {
  publisher : NativeLocalPublisherBinding
  stopped : Ref[Bool]
  current : () -> Bool
  with_response_read : (() -> Unit) -> Bool
  http : NativeLocalHttpSourceAccess
}

///|
/// Both consumers borrow the original start, publisher and current Read.
/// No recovery Work can obtain these I/O ports from a saved response.
fn NativeLocalFileEffectWork::open_original_keyed_site(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  store : @publication_store.Store,
  start : NativeValuesWorkStart,
  access : NativeLocalRelationOriginalAccess,
  owner_current : () -> Bool,
) -> NativeOriginalKeyedSite raise Error {
  let request = self.first.request
  guard journal.opening is JournalAcquired(host) else {
    raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  }
  let (principal, connection) = policy.subjects()
  let publisher = match
    host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      request,
      self.first.definition,
      policy.run_installation_name(),
      store,
      sdk_policy=policy.sdk_publication_store().map(_ => policy),
    ) {
    Ok(original) => original
    Err(issue) => raise FileEffectPublisherUnavailable(issue)
  }
  let stopped = Ref(false)
  let (current, with_response_read) = access.keyed_response_read_scope(
    journal,
    start,
    owner_current=() => !stopped.val && owner_current(),
  )
  let http = access
    .source_read_scope(grant => {
      self.acquisition.returned_source_credentials.push(grant)
    })
    .values_http_access(start, current)
  { publisher, stopped, current, with_response_read, http, }
}

///|
fn NativeLocalRelationOriginalAccess::for_keyed_site(
  self : Self,
  site : NativeLocalSiteKeyedPlan,
) -> Self {
  {
    ..self,
    source: RegisteredEffectKeyedSource({
      resource: site.resource,
      authority: site.authority,
    }),
  }
}

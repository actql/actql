///|
priv enum InstalledLocalResumedSubmission {
  ReopenTargetRead(@installed_host.NativeLocalTargetReadRecovery)
  ReopenPreparation(@installed_host.NativeLocalPreparationSelection)
  ReopenDebugEntry(
    @installed_host.NativeClientOriginalRunSelection,
    @publication.RunEvidenceValue,
    @installed_host.NativeLocalDebugSession,
    (String, () -> Bytes?)?,
  )
}

///|
/// Re-enter through the same adopted files, Account, registrations and
/// preparation budget as the original. The active journal selection is the
/// only input. A failed restoration cannot create a new submission or refusal.
async fn InstalledLocalSubmission::resume_checkpoint_submission(
  self : Self,
  owner : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  host : @installed_host.NativeLocalHostConnection,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  selected : InstalledLocalResumedSubmission,
  physical : InstalledLocalSourcePorts,
  scope : String,
  now : Double,
  yield_turn : async () -> Bool noraise,
  observe : (InstalledLocalAnswerObservation) -> Unit,
) -> Result[String, InstalledLocalSubmissionIssue] noraise {
  guard runtime.installed_assets() is Ok((assets, contracts)) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(Configuration)
  }
  let (principal, connection) = policy.subjects()
  let approved_preparation : Ref[
    @installed_host.NativeLocalApprovedPreparation?,
  ] = Ref(None)
  let result = try {
    let (record, held, policy, attempt) = match selected {
      ReopenDebugEntry(original, command, session, _) => {
        let (bound, record, attempt) = require_installed_local_submission(
          policy
          .select_debug_entry_in_original_read(
            journal,
            original,
            installation.namespace_id,
            command,
            session,
          )
          .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
          .bind(value => value.map_err(issue => DebugControl(issue))),
        )
        (record, None, bound, Some(attempt))
      }
      ReopenPreparation(original) => {
        let approved = require_installed_local_submission(
          journal
          .read_preparation_resume_input_in_original_read(
            original,
            principal,
            connection,
            installation.namespace_id,
          )
          .map_err(issue => Journal(issue)),
        )
        approved_preparation.val = Some(approved)
        (approved.submitted(), Some(approved), policy, Some(approved.attempt()))
      }
      ReopenTargetRead(target) => {
        guard @host.client_request_authority_scope_cid(
            target.selected.request(),
          ) ==
          scope else {
          return Err(Configuration)
        }
        let (record, window) = require_installed_local_submission(
          journal
          .read_target_resume_input_in_original_read(
            target.selected,
            principal,
            connection,
            installation.namespace_id,
          )
          .map_err(issue => Journal(issue)),
        )
        if window is Some((revision, expires_ms)) {
          let reference : InstalledLocalRunRef = {
            namespace_id: installation.namespace_id,
            scope,
            definition_cid: target.selected.run_definition_cid(),
          }
          observe((reference, revision, expires_ms))
        }
        (record, None, policy, None)
      }
    }
    input.admitted_intent = Some(
      @installed_host.native_client_submitted_intent(record),
    )
    require_installed_local_submission(
      journal
      .suspend_original_read_for_preparation()
      .map_err(issue => Journal(issue)),
    )
    let prepared = self.begin_request_preparation(
      input,
      @client.client_local_resource_policy(),
      owner.request_limits,
      grow_window=owner.has_yielded_submission(),
    )
    let returned = journal.resume_original_read_after_preparation()
    require_installed_local_submission(
      returned.map_err(issue => Journal(issue)),
    )
    require_installed_local_submission(prepared) |> ignore
    let context = require_installed_local_submission(
      journal
      .adopted_sdk_request_environment_in_original_read(policy)
      .map_err(issue => Journal(issue)),
    )
    let (environment, publication, _) = require_installed_local_submission(
      self.request_source_context(
        owner, journal, runtime, policy, scope, context,
      ),
    )
    require_installed_local_submission(
      journal
      .suspend_original_read_for_preparation()
      .map_err(issue => Journal(issue)),
    )
    let compiled = self.prepare(
      None,
      journal,
      input,
      environment,
      publication,
      contracts,
      assets,
      context.source,
      owner,
      installation,
      physical.site,
    )
    let returned = journal.resume_original_read_after_preparation()
    require_installed_local_submission(
      returned.map_err(issue => Journal(issue)),
    )
    let (preparation, authoring, inputs, input_issue, problem) = require_installed_local_submission(
      compiled,
    )
    if input_issue is Some(issue) {
      return Err(PureInputs(issue))
    }
    if problem is Some((cause, refusal)) {
      raise InstalledLocalSubmissionStop(
        if held is Some(_) {
          SourcePreparationRefused(refusal.problem())
        } else {
          Capacity(cause)
        },
      )
    }
    let configured = owner.retained.bind(original => {
      original.operator_model_http_installations()
    })
    if attempt is Some(attempt) {
      guard @installed_host.native_client_submitted_preparation(preparation)
        is Computation(_) else {
        return Err(PublicationUnavailable)
      }
      return self.run_computation(
        host,
        journal,
        runtime,
        owner,
        owner.root_primitives,
        (assets, contracts),
        policy,
        installation,
        input,
        {
          reference: @installed_host.native_client_submitted_intent_reference(
            record,
          ),
          attempt,
          name: None,
          restart: None,
        },
        preparation,
        authoring,
        inputs,
        environment,
        configured,
        None,
        physical,
        yield_turn,
        scope,
        now,
        approved_preparation=held,
        adopted_sources=context.source,
      )
    }
    guard selected is ReopenTargetRead(target) &&
      @installed_host.native_client_submitted_preparation(preparation)
      is EffectComputation(effect) else {
      return Err(PublicationUnavailable)
    }
    let result = self.run_file_effect(
      journal,
      runtime,
      host,
      owner,
      configured.unwrap_or([][:]),
      owner.root_primitives,
      contracts,
      policy,
      installation,
      input,
      ResumedTargetRead(target),
      physical,
      context.source,
      preparation,
      effect,
      environment,
      scope,
      at,
      now,
    )
    if result is Err(_) &&
      self.effect_work is Some(work) &&
      work.target_read_observation_window() is Some((revision, expires_ms)) {
      let reference : InstalledLocalRunRef = {
        namespace_id: installation.namespace_id,
        scope,
        definition_cid: target.selected.run_definition_cid(),
      }
      observe((reference, revision, expires_ms))
    }
    result
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
  guard result is Err(issue) &&
    approved_preparation.val is Some(approved) &&
    installed_approval_preparation_problem(issue) is Some(problem) else {
    return result
  }
  journal
  .outside_original_read(() => {
    self
    .close_work()
    .bind(_ => self.close_request())
    .bind(_ => {
      self.file
      .close_request_scope(self.scope, self.managed, () => self.managed = None)
      .map_err(issue => RequestScope(issue))
    })
  })
  .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
  .bind(value => value)
  .bind(_ => {
    self.publication_store
    .open(runtime, journal, installation, owner.root_primitives)
    .bind(store => {
      let original = approved.submitted()
      let submitted : InstalledLocalSubmissionReference = {
        reference: @installed_host.native_client_submitted_intent_reference(
          original,
        ),
        attempt: approved.attempt(),
        name: None,
        restart: None,
      }
      installed_local_record_preparation_refusal(
        journal,
        policy,
        original,
        submitted,
        scope,
        problem,
        unclaimed=Some((approved, store)),
      )
    })
  })
}

///|
fn installed_approval_preparation_problem(
  issue : InstalledLocalSubmissionIssue,
) -> (String, String)? {
  match issue {
    SourcePreparationRefused(problem) | AdoptionRefusal(problem) =>
      Some(problem)
    Capacity(cause) =>
      cause.initial_input_refusal().map(refusal => refusal.problem())
    _ if installed_approval_capacity_issue(issue) =>
      Some(("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"))
    _ => None
  }
}

///|
async fn InstalledLocalSdkLease::drive_target_read(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  https_target : (String, (String) -> Bytes?)?,
  observe : (InstalledLocalAnswerObservation) -> Unit,
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  self.drive_resumed_submission(
    ReopenTargetRead({
      selected,
      current_account: https_target.map(pair => pair.1),
    }),
    now,
    yield_turn,
    ports,
    https_target.map(pair => pair.0),
    observe,
  )
}

///|
async fn InstalledLocalSdkLease::drive_resumed_submission(
  self : Self,
  selected : InstalledLocalResumedSubmission,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  realization : String?,
  observe : (InstalledLocalAnswerObservation) -> Unit,
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  run_installed_local_submission(
    self.original,
    self.connection,
    ResumeCheckpoint(selected, realization, observe),
    now(),
    {
      engine: ports.engine,
      site: self.original.site_source_ports(),
      site_stop: ports.site.stop_port(),
      site_request: ports.site,
    },
    () => await_installed_local_turn(yield_turn),
    source_answer=ports.decide.host_answer(),
  ).map(_ => ())
}

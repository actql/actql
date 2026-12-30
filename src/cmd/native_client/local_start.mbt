///|
#borrow(bytes)
extern "C" fn local_utc_now_ffi(bytes : Bytes, length : Int32) -> Bool = "actql_native_client_utc_now"

///|
// An empty value on clock failure is refused by the existing timestamp owner.
// It must never be replaced by a caller date or a previously sampled time.
fn local_utc_now() -> String {
  let bytes = Bytes::make(25, 0)
  if local_utc_now_ffi(bytes, bytes.length()) {
    @utf8.decode(bytes[:24].to_owned()) catch {
      _ => ""
    }
  } else {
    ""
  }
}

///|
fn local_submit_allowed(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  scope : String,
  business~ : LocalCommandBusinessPreparation? = None,
) -> Bool {
  match business {
    Some(original) =>
      original.scope == scope &&
      physical_equal(original.host, host) &&
      local_captured_run_operation_allowed(
        original.capture,
        settings,
        scope,
        "submit",
      )
    None => local_run_operation_allowed(host, settings, crypto, scope, "submit")
  }
}

///|
fn local_run_operation_allowed(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  scope : String,
  operation : String,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> Bool {
  native_timing_count(19)
  if capture is Some(original) {
    return local_captured_run_operation_allowed(
      original, settings, scope, operation,
    )
  }
  host.authority_scope_cid(settings.principal, settings.connection, crypto)
  is Ok(current) &&
  current == scope &&
  host.authorize({
    principal: settings.principal,
    connection: settings.connection,
    resource: "run",
    operation,
  })
  is Ok(Allow(_))
}

///|
// Existing Account decision under the actual captured Read. Currentness is
// checked by these same authority ports; a live Command or matching scope
// alone never supplies submit/cancel/lookup permission. Keep both callers on
// this one decision without allocating another optional capture wrapper.
fn local_captured_run_operation_allowed(
  original : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  scope : String,
  operation : String,
) -> Bool {
  original.authority_scope_cid_in_original_read(
    settings.principal,
    settings.connection,
  )
  is Ok(current) &&
  current == scope &&
  original.authorize_in_original_read({
    principal: settings.principal,
    connection: settings.connection,
    resource: "run",
    operation,
  })
  is Ok(Allow(_))
}

///|
// Allocate a new opaque generation once, before the existing Store persists
// its payload custody. Replayed submissions never enter this allocation path.
fn local_generation_cid(
  crypto : @local_crypto.Library,
) -> String raise ClientStop {
  native_timing_begin(23)
  defer native_timing_end(23)
  @run_host.generate_local_opaque_cid(count => crypto.random_bytes(count), nonce => {
    crypto
    .sha256_hasher()
    .bind(hash => hash.update(nonce).bind(_ => hash.finish_hex()))
  }).unwrap_or_else(() => stop("LocalGenerationUnavailable"))
}

///|
async fn local_submission_start(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  sqlite : @local_sqlite.Library,
  environment : @checked.CheckEnvironment,
  child : @argparse.Matches,
  business : LocalCommandBusinessPreparation,
  approved_preparation~ : @local_host.NativeLocalApprovedPreparation? = None,
) -> String raise ClientStop {
  let current = () => business.current(host, settings, environment)
  let scope = business.scope
  let capture = business.capture
  let observe_retained = (
    reference : @local_host.NativeClientSubmissionReference,
  ) => {
    let (_, _, observed) = local_submission_lookup_original(
      host,
      settings,
      crypto,
      () => reference,
      capture=Some(capture),
      namespace_id=Some(business.run_installation.namespace_id),
    )
    if observed is Submitted(record) &&
      @local_host.native_local_submission_record_phase(record)
      is HeldPreparation {
      return business.original.local_held_request_reply(host, record)
    }
    let saved = local_public_run_state_selection(
      host,
      settings,
      crypto,
      reference,
      capture=Some(capture),
    )
    local_saved_run_reply(saved.state())
  }
  let name = optional(child, "request-name")
  let authority : @local_host.NativeLocalSubmissionAuthority = match name {
    Some(name) => {
      let policy = local_named_submission_policy(business.configuration)
      guard policy.sdk_publication_store() is Some(store) &&
        store.namespace_id == business.run_installation.namespace_id else {
        stop("LocalNamedSubmissionPolicyUnavailable")
      }
      AdoptedPolicy(policy, { name: Some(name), restart: None, })
    }
    None => SelectedSubjects(settings.principal, settings.connection, current)
  }
  if business.model_compilation is Err(BeforeAdmission(failure)) {
    if approved_preparation is None {
      // A retained primary diagnostic alone cannot revoke the Read. An
      // invalid Host/Read cannot disclose history even if preparation failed.
      guard business.original_selection_current(host, settings, environment) else {
        stop("LocalBusinessOriginalUnavailable")
      }
      guard capture.local_submission_current_in_original_read(
        settings.principal,
        settings.connection,
        scope,
      ) else {
        stop("LocalSubmissionAuthorizationDenied")
      }
      // A preparation failure may race an original admission. Reuse the
      // read-only election and never nominate a new candidate in this path.
      let named = match authority {
        AdoptedPolicy(policy, { name: Some(name), .. }) => Some((policy, name))
        _ => None
      }
      let observed = observe_local_submission_candidate(
        capture,
        settings.principal,
        settings.connection,
        scope,
        business.intent,
        business.submission.map(selected => selected.reference),
        Some(business.run_installation.namespace_id),
        named,
      )
      if observed is Some(record) {
        let retained = @local_host.native_client_submitted_intent(record)
        if name is None &&
          @run_host.client_submitted_intent_wire(retained) !=
          @run_host.client_submitted_intent_wire(business.intent) {
          stop("LocalSubmissionIntentConflict")
        }
        match @local_host.native_local_submission_record_phase(record) {
          HeldPreparation =>
            return business.original.local_held_request_reply(host, record)
          AlreadyAdmitted(_) =>
            return observe_retained(
              @local_host.native_client_submitted_intent_reference(record),
            )
          PreparationRefused(code, classification) => {
            guard local_captured_run_operation_allowed(
              capture, settings, scope, "read",
            ) else {
              stop("LocalSubmissionAuthorizationDenied")
            }
            local_stop_recorded_preparation_refusal(code, classification)
          }
          AwaitingAdmission if name is Some(_) =>
            stop("LocalSubmissionAcceptanceUnknown")
          AwaitingAdmission => ()
        }
      }
    }
    return business.original.stop_model_preparation(failure)
  }
  if !current() {
    stop("LocalBusinessOriginalUnavailable")
  }
  let selection : LocalRunSubmission = match approved_preparation {
    None => business.select_run_submission(settings, child)
    Some(approved) =>
      {
        reference: @local_host.native_client_submitted_intent_reference(
          approved.submitted(),
        ),
        attempt: approved.attempt(),
        fresh: false,
      }
  }
  let reference = selection.reference
  let attempt = selection.attempt
  let observe_original = () => observe_retained(reference)
  let correlate_failure = message => {
    let publication = business.original.business.bind(owner => {
      match (owner.publication_failure, owner.file_publication_failure) {
        (Some(Publication(issue)), _) | (_, Some(CapturedPublication(issue))) =>
          Some(issue)
        _ => None
      }
    })
    local_run_submission_failure(
      selection,
      message,
      publication~,
      primary=business.original.primary,
    )
  }
  try {
    let run = business.run_installation
    let refusal_policy = () => {
      local_run_policy_binding(host, settings, crypto, business=Some(business)).unwrap_or_else(() => {
          stop("LocalRunPolicyOriginalUnavailable")
        },
      )
    }
    let preparation_refusal : @local_host.NativeLocalSubmissionPreparationRefusal? = match
      (business.input_refusal, business.model_compilation) {
      (Some(refusal), _) =>
        Some(InitialInput(refusal_policy(), refusal.problem()))
      (_, Err(ConfirmedRefusal(_, problem))) =>
        Some(PreparedInput(refusal_policy(), problem))
      _ => None
    }
    let original = match
      capture.begin_prepared_local_submission(
        {
          authority,
          scope,
          reference,
          preparation: business.preparation,
          intent: business.intent,
          preparing_attempt: (run.namespace_id, attempt),
        },
        () => @env.now().to_double(),
        business.cancelled_submission_save_ports(settings, sqlite),
        preparation_refusal~,
        approved_preparation~,
      ) {
      Ok(PrepareRun(record)) => record
      Ok(ExistingPreparation(record)) =>
        return business.original.local_held_request_reply(host, record)
      Ok(ExistingRun(_, _, Some(saved))) => return local_saved_run_reply(saved)
      Ok(ExistingRun(_, retained, None)) => return observe_retained(retained)
      Ok(RefusedPreparation(record, _)) => {
        guard @local_host.native_local_submission_record_phase(record)
          is PreparationRefused(code, classification) else {
          stop("LocalSubmissionAcceptanceUnknown")
        }
        if business.model_compilation
          is Err(ConfirmedRefusal(issue, (original, _))) &&
          original == code {
          business.original.retain_primary(CommandBusinessModelHttp(issue))
        }
        local_stop_recorded_preparation_refusal(code, classification)
      }
      Ok(ExistingName(NamedSubmission(_, record))) =>
        match @local_host.native_local_submission_record_phase(record) {
          HeldPreparation =>
            return business.original.local_held_request_reply(host, record)
          AlreadyAdmitted(_) =>
            return observe_retained(
              @local_host.native_client_submitted_intent_reference(record),
            )
          PreparationRefused(code, classification) =>
            local_stop_recorded_preparation_refusal(code, classification)
          AwaitingAdmission => stop("LocalSubmissionAcceptanceUnknown")
        }
      Ok(ExistingName(_)) => stop("LocalSubmissionAcceptanceUnknown")
      Err(Recording(Authority)) => stop("LocalSubmissionAuthorizationDenied")
      Err(Recording(JournalCapacity(@run_host.CapacityExceeded))) => {
        command_preparation_diagnostic.val = SubmittedJournalCapacity
        stop("LocalSubmittedIntentCapacityExceeded")
      }
      Err(Recording(JournalCapacity(_))) =>
        stop("LocalSubmissionAdmissionUnavailable")
      Err(Recording(Journal(issue))) => {
        local_report_submission_failure(issue)
        if name is Some(_) {
          stop(local_named_submission_issue(issue))
        }
        if issue.requires_transaction_reconciliation() {
          stop("LocalSubmissionAcceptanceUnknown")
        }
        stop("LocalSubmissionAcceptanceUnavailable")
      }
      Err(Refusal(issue)) => {
        if preparation_refusal is Some(_) &&
          issue.requires_transaction_reconciliation() {
          local_report_submission_failure(issue)
          stop("LocalSubmissionAcceptanceUnknown")
        }
        stop(local_host_issue(issue))
      }
      Err(Recovery(issue)) => raise issue
    }
    if name is Some(_) && !current() {
      stop("LocalSubmissionAuthorizationDenied")
    }
    let preparation = business.preparation
    guard @local_host.native_client_submitted_preparation(preparation)
      is Computation(prepared) else {
      match
        local_effect_prepare_start(
          host,
          settings,
          crypto,
          preparation,
          reference,
          original,
          run,
          scope,
          business=Some(business),
        ) {
        AlreadyAccepted => return observe_original()
        AuthoritySupplierUnavailable => ()
      }
      // A Native Model original may already own accepted/started Source work.
      // Its remaining continuation is still unavailable; never report that
      // partial work as a completed Run, checkpoint, write or retry permit.
      stop("LocalEffectAuthoritySupplierUnavailable")
    }
    let model = business.configured_model_compilation(prepared)
    guard business.profile is Some(profile) else {
      stop("LocalBusinessOriginalUnavailable")
    }
    if profile.source_free && run.source_free is None {
      stop("LocalValuesInstallationRequired")
    }
    let runtime_selection = local_business_policy_result(
      business,
      capture.runtime_submission_assets_in_original_read(
        reference, preparation, 1000,
      ),
    )
    let run = match runtime_selection {
      Ok(Accepted) => return observe_original()
      Ok(Pending(None)) =>
        if model is Some(_) {
          let installed = run.source_free.unwrap_or_else(() => {
            stop("LocalValuesInstallationRequired")
          })
          {
            ..run,
            source_free: Some(
              local_current_values_installation(
                installed,
                business.assets,
                business.installed_contracts,
              ),
            ),
          }
        } else {
          run
        }
      Ok(Pending(Some((assets, installed_contracts)))) => {
        let installed = run.source_free.unwrap_or_else(() => {
          stop("LocalValuesInstallationRequired")
        })
        {
          ..run,
          source_free: Some(
            local_current_values_installation(
              installed, assets, installed_contracts,
            ),
          ),
        }
      }
      Err(_) => stop("LocalRuntimeSubmissionUnavailable")
    }
    // Business preparation admitted normalization on this exact checked
    // owner before acquiring execution or a durable attempt.
    if !(@local_host.native_client_submitted_preparation(business.preparation)
      is Computation(original_prepared) &&
      physical_equal(original_prepared, prepared)) {
      stop("LocalBusinessOriginalUnavailable")
    }
    let request = @local_host.prepare_native_local_values_submission_identity(
      prepared, scope, reference,
    ).unwrap_or_else(() => stop("LocalRequestIdentityUnavailable"))
    let policy_binding = local_run_policy_binding(
      host,
      settings,
      crypto,
      business=Some(business),
    ).unwrap_or_else(() => stop("LocalRunPolicyOriginalUnavailable"))
    local_run_prepared_computation(
      business, settings, sqlite, policy_binding, run, prepared, request, original,
      attempt, observe_original, correlate_failure, profile, model,
    )
  } catch {
    ClientStop(message) => stop(correlate_failure(message))
  }
}

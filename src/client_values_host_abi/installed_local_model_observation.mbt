///|
/// A control Read never takes over a live producer. Only a cold Host can
/// borrow the original writer to finish an already settled initial Model.
async fn InstalledPublicationStatusOwner::complete_observed_model(
  self : Self,
  selected : @installed_host.NativeClientOriginalRunSelection,
  realization : String?,
  ports : InstalledLocalCheckpointPorts,
) -> Result[Bool, InstalledLocalRuntimeIssue] noraise {
  if !selected.may_need_model_completion() {
    return Ok(false)
  }
  let original = match self {
    LocalStatus(lease, _) => lease.original
    ConfiguredHttpsStatus(runtime, _, _, _) => runtime
  }
  guard original.submissions.is_empty() &&
    original.static_check is None &&
    original.https_body is None &&
    original.saved_read is None &&
    original.checkpoint_answer is None else {
    return Ok(false)
  }
  guard self.current() &&
    original.journal is Some(journal) &&
    original.runtime is Some(runtime) else {
    return Err(Adoption(Closed))
  }
  let (connection, authority, answer_origin) = match self {
    LocalStatus(lease, _) =>
      (
        lease.connection,
        InstalledLocalSubmitAuthority::AdoptedLocal,
        Some(@installed_host.AdoptedLocalCheckpointAnswer),
      )
    ConfiguredHttpsStatus(_, principal, account, _) => {
      guard realization is Some(name) &&
        original.connections.connect() is Some(connection) else {
        return Err(Adoption(Closed))
      }
      let origin = ports.reviewerAccount.map(current => {
        @installed_host.ConfiguredHttpsCheckpointAnswer(
          principal, current, name,
        )
      })
      (connection, ConfiguredHttps(principal, name, account), origin)
    }
  }
  defer (if self is ConfiguredHttpsStatus(_, _, _, _) {
    connection.seal()
    connection.release()
  })
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let retained : Ref[InstalledLocalSubmission?] = Ref(None)
  let result = journal.with_original_read_async(
    host => {
      let current_policy = () => {
        installed_local_submit_policy(
          journal,
          authority,
          ObserveRetainedSubmission,
        )
      }
      let policy = match current_policy() {
        Ok(value) => value
        // Read permission alone neither authorizes a Write nor prevents
        // returning the already admitted, unmodified observation.
        Err(
          ConfiguredHttpsWrite(
            ConfiguredHttpsWriteDenied
            | ConfiguredHttpsWriteDecision(_),
          ),
        )
        | Err(Journal(Journal(AuthorizationDenied))) => return Ok(false)
        Err(issue) => return Err(InstalledLocalRuntimeIssue::Submission(issue))
      }
      let (principal, subject) = policy.subjects()
      let read = match authority {
        AdoptedLocal =>
          journal.admit_run_read_in_original_read(principal, subject)
        ConfiguredHttps(peer, _, account) => {
          guard account() is Some(wire) else {
            return Err(Adoption(Journal(AuthorizationDenied)))
          }
          journal.admit_configured_https_run_read_in_original_read(peer, wire)
        }
      }
      let read = match read {
        Ok(value) => value
        Err(RunReadScope(issue)) => return Err(Adoption(issue))
        Err(_) => return Err(Adoption(Journal(AuthorizationDenied)))
      }
      let write = match authority {
        AdoptedLocal => @installed_host.LocalSubmission
        ConfiguredHttps(_, _, _) => {
          guard policy.configured_https_write() is Some((_, grant)) else {
            return Ok(false)
          }
          @installed_host.ConfiguredSubmission(grant)
        }
      }
      let (admission, intent) = match
        journal.observed_model_resolution_in_original_read(
          read, selected, write,
        ) {
        Ok(@installed_host.ObserveSavedModel) => return Ok(false)
        Ok(@installed_host.ResolveSavedModel(admission, intent)) =>
          (admission, intent)
        Err(issue) => return Err(Adoption(issue))
      }
      guard policy.sdk_publication_store() is Some(installation) &&
        @publication.run_definition_namespace(selected.definition()) ==
        Some(installation.namespace_id) &&
        runtime.installed_assets() is Ok(assets) else {
        return Err(Submission(Environment))
      }
      if journal.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          policy,
          capacity_policy=original.capacity_policy,
        )
        is Err(issue) {
        return Err(Adoption(issue))
      }
      let claimant = match
        @host.generate_local_opaque_cid(
          count => original.crypto.random_bytes(count),
          nonce => Ok(@sha.hex(nonce)),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Crypto(issue))
      }
      let opened = match
        open_installed_model_completion_request(
          original,
          connection,
          journal,
          runtime,
          policy,
          installation,
          { admitted_intent: Some(intent), },
          submission => {
            submission.read_metadata = Some((journal, metadata))
            retained.val = Some(submission)
          },
        ) {
        Ok(value) => value
        Err(Store(Filesystem(@local_filesystem.AdvisoryLockHeld))) =>
          return Ok(false)
        Err(issue) => return Err(Submission(issue))
      }
      let configured = original.retained.bind(value => {
        value.operator_model_http_installations()
      })
      opened
      .complete_initial_model(
        host,
        journal,
        runtime,
        original,
        assets,
        current_policy,
        claimant,
        admission,
        selected.reference(),
        configured.unwrap_or([][:]),
        answer_origin,
        ports.site,
        ports.engine,
        () => {
          @async.pause()
          true
        },
        settled_only=true,
      )
      .map_err(issue => Submission(issue))
    },
    retained_metadata=metadata,
  )
  let outcome = result
    .map_err(issue => InstalledLocalRuntimeIssue::Adoption(issue))
    .bind(value => value)
  guard retained.val is Some(submission) else {
    guard journal.return_original_read_metadata(metadata) else {
      return Err(Adoption(OriginalResourceScopePending))
    }
    return outcome
  }
  let cleanup = submission.close_after_physical_children()
  if cleanup is Ok(_) {
    original.forget_submission(submission)
  } else if original.submission_slot(submission) is Some(slot) {
    slot.stage = ReturnBlocked
    journal.notify_original_read_return()
  }
  outcome.bind(completed => {
    cleanup.map(_ => completed).map_err(issue => Submission(issue))
  })
}

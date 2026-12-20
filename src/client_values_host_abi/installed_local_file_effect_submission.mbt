///|
fn InstalledLocalSubmission::run_direct_file_effect(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  root_primitives : @local_filesystem.LocalRootPrimitives,
  contracts : @client.ClientInstalledSequenceContracts,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  submitted : InstalledLocalSubmissionReference,
  preparation : @installed_host.NativeClientSubmittedPreparation,
  prepared : @host.PreparedClientEffectComputation,
  scope : String,
  observed_at : String,
  now : Double,
) -> Result[String, InstalledLocalSubmissionIssue] {
  guard self.file.declared_sources() is Some(sources) &&
    self.parent is Some(parent) &&
    self.body is Some(@installed_host.Effect(body)) &&
    self.scope.original_execution() is Some((arena, execution)) &&
    installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    return Err(Configuration)
  }
  let max_bytes = installation.store_record_bytes.to_int()
  let reference = submitted.reference
  let request_id = @installed_host.native_client_submission_request_id(
    reference,
  )
  let intent_cid = @host.client_submitted_intent_cid(input.intent())
  try {
    let request = require_installed_local_submission(
      @installed_host.native_local_effect_request_identity(
        preparation,
        scope,
        request_id,
        submitted_input_cid=Some(intent_cid),
      ).map_err(_ => UnsupportedProfile),
    )
    let (retention, issued_at, until) = match
      journal.prepare_local_compiled_run_in_original_read(
        policy, reference, preparation, request, observed_at, now,
      ) {
      Ok(PrepareCompiledRun(retention, issued_at, until)) =>
        (retention, issued_at, until)
      Ok(ObserveAcceptedRun) =>
        return installed_local_observe_accepted_reply(
          journal,
          policy,
          submitted,
          input,
          installation.namespace_id,
          scope,
          now,
        ).bind(reply => {
          match reply {
            Some(original) => Ok(original)
            None => Err(PublicationUnavailable)
          }
        })
      Ok(RetentionUnavailable) => return Err(PublicationUnavailable)
      Err(issue) => return Err(Journal(issue))
    }
    let installation = { ..installation, retention, }
    let configuration = require_installed_local_submission(
      journal.configuration_in_original_read().map_err(issue => Journal(issue)),
    )
    guard @installed_host.prepare_native_local_file_effect_sources(
        prepared,
        Some((sources.declarations, sources.listings)),
      )
      is Some(source_inputs) else {
      return Err(UnsupportedProfile)
    }
    let first = require_installed_local_submission(
      @installed_host.compile_native_local_effect(
        preparation,
        scope,
        configuration.configuration_cid(),
        installation.namespace_id,
        request_id,
        issued_at,
        until,
        request=Some(request),
        source_inputs~,
      ).map_err(_ => UnsupportedProfile),
    )
    let query_contracts = if source_inputs.is_empty() {
      None
    } else {
      require_installed_local_submission(
        runtime.query_contract_assets().map_err(_ => Environment),
      )
    }
    let (work, managed) = require_installed_local_submission(
      self.with_request_preparation(journal, () => {
        first
        .adopt_file_effect_work(
          parent,
          input,
          body,
          sources.effect_writes,
          contracts,
          max_bytes,
          work => self.effect_work = Some(work),
          () => self.body = None,
          query_contracts~,
        )
        .map(adopted => {
          self.managed = Some(adopted.1)
          self.parent = None
          adopted
        })
        .map_err(issue => {
          match issue {
            Body(cause) => RequestBody(cause)
            ModelScope(cause) => Managed(cause)
            _ => PublicationUnavailable
          }
        }) catch {
          issue => Err(EffectPlan(issue))
        }
      }),
    )
    let mut proposal = None
    let mut target = None
    let project_issue = issue => {
      installed_local_direct_file_effect_issue(issue, proposal, target)
    }
    let current = () => {
      self.effect_work is Some(original) &&
      physical_equal(original, work) &&
      self.managed is Some(original_run) &&
      physical_equal(original_run, managed)
    }
    let accepted = work.run_direct_in_original_read(
      journal,
      policy,
      installation,
      { reference, preparation, issued_at, now, },
      managed,
      sources.effect_writes,
      max_bytes,
      {
        arena,
        execution,
        root_primitives: Some(root_primitives),
        open_store: fn() raise Error {
          require_installed_local_submission(
            self.publication_store.open(
              runtime,
              journal,
              installation,
              root_primitives,
              execution~,
            ),
          )
        },
        owner_current: current,
        execution_current: current,
        clock: () => {
          @values.epoch_milliseconds_timestamp(
            @env.now().to_double().to_int64(),
          ).unwrap_or(observed_at)
        },
        open_source_in_request: body => {
          self.with_direct_effect_request(journal, () => body(), project_issue)
        },
        in_request: body => {
          self.with_direct_effect_request(journal, body, project_issue)
        },
        report_proposal: issue => if proposal is None { proposal = Some(issue) },
        report_target: issue => if target is None { target = Some(issue) },
      },
    ) catch {
      issue => return Err(project_issue(issue))
    }
    guard @installed_host.native_client_submitted_run_admission(accepted)
      is Some(admitted) else {
      return Err(PublicationUnavailable)
    }
    installed_local_ready_reply(
      admitted,
      submitted,
      input.intent(),
      installation.namespace_id,
      scope,
      "recorded",
    )
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn[T] InstalledLocalSubmission::with_direct_effect_request(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  work : () -> T raise Error,
  project_issue : (Error) -> InstalledLocalSubmissionIssue,
) -> T raise InstalledLocalSubmissionStop {
  require_installed_local_submission(
    self.with_request_preparation(journal, () => {
      Ok(work()) catch {
        issue => Err(project_issue(issue))
      }
    }),
  )
}

///|
fn installed_local_direct_file_effect_issue(
  original : Error,
  proposal : @installed_host.NativeLocalEffectProposalIssue?,
  target : @installed_host.NativeLocalFileEffectTargetIssue?,
) -> InstalledLocalSubmissionIssue {
  match original {
    InstalledLocalSubmissionStop(issue) => issue
    @installed_host.NativeLocalFileEffectAcceptanceIssue::Journal(issue)
    | @installed_host.NativeLocalFileEffectAcceptanceIssue::Publication(
      Binding(issue),
    ) => Journal(issue)
    @installed_host.NativeLocalFileEffectAcceptanceIssue::Materials(issue) =>
      EffectAcceptance(issue)
    @installed_host.NativeLocalFileEffectAcceptanceIssue::Publication(
      Installation(issue),
    ) => Reference(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Journal(issue) =>
      Journal(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Authority(issue) =>
      SourceWork(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Host(issue) =>
      Managed(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Review(Persistence(issue)) =>
      ModelWork(issue)
    _ =>
      match (proposal, target) {
        (Some(issue), _) => EffectProposal(issue)
        (
          _,
          Some(@installed_host.NativeLocalFileEffectTargetIssue::Managed(issue)),
        ) => Managed(issue)
        _ => PublicationUnavailable
      }
  }
}

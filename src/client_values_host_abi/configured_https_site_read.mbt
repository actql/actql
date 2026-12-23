///|
/// The installed Node Site lends its existing physical reader to a checked slot.
#external
pub type NodeConfiguredHttpsSite

///|
#external
priv type NodeConfiguredHttpsSiteProfile

///|
#external
priv type NodeConfiguredHttpsSiteOutcome

///|
#external
priv type NodeConfiguredHttpsSiteKeyedOutcome

///|
#external
priv type NodeConfiguredHttpsKeyedRowOperations

///|
extern "js" fn configured_https_keyed_row_operations(
  start : (
    @rows.RowKeyedAcquisition,
    String,
    (@rows.RowAttempt) -> Bool,
    @resources.Ledger,
    Int64,
    Int64,
    (@rows.RowAttempt) -> Bool,
  ) -> Result[@rows.RowRun, @rows.RowHostIssue],
  begin : (@rows.RowRun, @values.ReferenceIssuer) -> Result[
    Unit,
    @rows.RowHostIssue,
  ],
  charge : (@rows.RowRun, Bytes) -> Result[
    @rows.RowPageCharge,
    @rows.RowHostIssue,
  ],
  consume : (@rows.RowRun, @rows.RowPageCharge) -> Result[
    Unit,
    @rows.RowHostIssue,
  ],
  begin_page : (@rows.RowRun, @rows.RowPageCharge, Bytes) -> Result[
    Unit,
    @rows.RowHostIssue,
  ],
  advance : (@rows.RowRun, Int32) -> Result[
    FixedArray[Int32],
    @rows.RowHostIssue,
  ],
  finish : (@rows.RowRun) -> Result[Unit, @rows.RowHostIssue],
  attempt : (@rows.RowRun) -> @rows.RowAttempt,
  retain : (@rows.RowRun) -> Result[
    @rows.RowKeyedSourceCapture,
    @rows.RowHostIssue,
  ],
  close : (@rows.RowRun) -> Result[Unit, @rows.RowHostIssue],
) -> NodeConfiguredHttpsKeyedRowOperations =
  #| (start, begin, charge, consume, beginPage, advance, finish, attempt, retain, close) =>
  #|   ({start, begin, charge, consume, beginPage, advance, finish, attempt, retain, close})

///|
fn configured_https_original_keyed_rows() -> NodeConfiguredHttpsKeyedRowOperations {
  configured_https_keyed_row_operations(
    @rows.start_accounted_keyed_row_acquisition,
    (run, issuer) => {
      @rows.begin_keyed_row_run(run, reference_issuer=Some(issuer))
    },
    @rows.charge_row_run_page,
    @rows.consume_row_run_observation_charge,
    @rows.begin_charged_row_run_keyed_page,
    (run, quantum) => {
      @rows.advance_row_run_keyed_page(run, quantum).map(poll => {
        match poll {
          KeyedPageContinue(work~) => [0, 0, work]
          KeyedPageComplete(rows~, work~) => [1, rows, work]
        }
      })
    },
    @rows.finish_row_run,
    @rows.row_run_attempt,
    @rows.retain_keyed_row_run,
    @rows.close_accounted_row_run,
  )
}

///|
extern "js" fn NodeConfiguredHttpsSite::supplied(self : Self) -> Bool =
  #| value => value !== undefined

///|
extern "js" fn NodeConfiguredHttpsSite::abort(self : Self) -> Unit = "owner => owner.abort()"

///|
fn NodeConfiguredHttpsSite::stop_port(self : Self) -> (() -> Unit)? {
  if self.supplied() {
    Some(() => self.abort())
  } else {
    None
  }
}

///|
extern "js" fn NodeConfiguredHttpsSite::describe_original(
  self : Self,
  source_ref : String,
) -> NodeConfiguredHttpsSiteProfile = "(owner, source) => owner.describe(source)"

///|
extern "js" fn NodeConfiguredHttpsSiteProfile::supplied(self : Self) -> Bool =
  #| value => value !== undefined

///|
extern "js" fn NodeConfiguredHttpsSiteProfile::profile_fields(
  self : Self,
  convert : (
    String,
    AuthorizationAccount?,
    @rows.RowDeclaration,
    @rows.RowInputLimits,
    Int64,
    Int64,
  ) -> @installed_host.NativeLocalSiteProfile,
  convert_capacity : (
    String,
    AuthorizationAccount?,
    @rows.RowDeclaration,
    @execution.ExecutionCapacity,
    Bool,
    @rows.RowInputLimits,
    Int64,
    Int64,
  ) -> @installed_host.NativeLocalSiteProfile,
) -> @installed_host.NativeLocalSiteProfile =
  #| (profile, convert, convert_capacity) => {
  #|   const {connection, account, declaration, provider, listing_report, input_limits, transfer_bytes, execution_bytes} = profile
  #|   if (provider !== undefined) return convert_capacity(connection, account, declaration, provider, false, input_limits, transfer_bytes, execution_bytes)
  #|   if (listing_report !== undefined) return convert_capacity(connection, account, declaration, listing_report, true, input_limits, transfer_bytes, execution_bytes)
  #|   return convert(connection, account, declaration, input_limits, transfer_bytes, execution_bytes)
  #| }

///|
fn configured_https_source_facts(
  original : @client.ClientInstalledOriginalSourceRead,
) -> Result[FixedArray[String], String] {
  let facts = match original {
    OriginalQueryRead(_, requirement, _, _) =>
      @planning.query_requirement_source_evidence_facts(requirement)
    OriginalWholeRead(_, acquisition, _, _) =>
      @planning.source_acquisition_evidence_facts(acquisition)
    SourceOccurrenceMismatch => None
  }
  guard facts is Some(value) else {
    return Err("CheckedSourceEvidenceFactsUnavailable")
  }
  Ok(@planning.query_source_evidence_fact_values_fixed(value))
}

///|
fn configured_https_keyed_source_facts(
  acquisition : @host.ClientKeyedAcquisition,
) -> Result[FixedArray[String], String] {
  match @host.client_keyed_acquisition_source_evidence_facts(acquisition) {
    Some(facts) => Ok(@planning.query_source_evidence_fact_values_fixed(facts))
    None => Err("CheckedSourceEvidenceFactsUnavailable")
  }
}

///|
fn configured_https_keyed_target(
  input : @installed_host.NativeLocalSiteKeyedRequest,
) -> Result[FixedArray[String], @rows.RowHostIssue] {
  @rows.prepare_keyed_row_capacity(
    @host.client_keyed_acquisition_owner(input.acquisition),
    @host.client_keyed_acquisition_facts(input.acquisition),
    input.declaration,
    @client.installed_keyed_row_limits(
      input.page_bytes,
      input.page_bytes,
      1000000,
    ),
  ).bind(capacity => {
    @rows.keyed_row_capacity_target(capacity, input.declaration).map(target => {
      FixedArray::makei(target.1.length() + 1, index => {
        if index == 0 {
          target.0
        } else {
          target.1[index - 1]
        }
      })
    })
  })
}

///|
fn configured_https_keyed_row_acquisition(
  input : @installed_host.NativeLocalSiteKeyedRequest,
) -> Result[@rows.RowKeyedAcquisition, @rows.RowHostIssue] {
  guard @host.client_keyed_request_value(input.request, input.acquisition)
    is Some(original) else {
    return Err(InvalidState)
  }
  @rows.prepare_keyed_row_acquisition(
    @host.client_keyed_acquisition_owner(input.acquisition),
    @host.client_keyed_acquisition_facts(input.acquisition),
    original,
    input.declaration,
    @client.installed_keyed_row_limits(
      input.page_bytes,
      input.page_bytes,
      1000000,
    ),
    input_available=Some(() => {
      @host.client_keyed_request_matches_acquisition(
        input.request,
        input.acquisition,
      )
    }),
  )
}

///|
extern "js" fn NodeConfiguredHttpsSite::read_keyed_original(
  self : Self,
  source : String,
  prepared : @host.PreparedClientProgram,
  acquisition : @host.ClientKeyedAcquisition,
  request : @host.ClientKeyedRequest,
  request_identity : @host.ClientRequestIdentity,
  managed : @client.ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  current : () -> Bool,
  source_facts : (@host.ClientKeyedAcquisition) -> Result[
    FixedArray[String],
    String,
  ],
  target : () -> Result[FixedArray[String], @rows.RowHostIssue],
  row_acquisition : () -> Result[@rows.RowKeyedAcquisition, @rows.RowHostIssue],
  rows : NodeConfiguredHttpsKeyedRowOperations,
  locate : () -> @js_async.Promise[Result[String, String]],
  charge : (Int32) -> Result[Unit, String],
  capture_content : (Bytes, String, String, String) -> Result[String, String],
  issuer : @values.ReferenceIssuer,
) -> @js_async.Promise[NodeConfiguredHttpsSiteKeyedOutcome] =
  #| (site, source, prepared, acquisition, request, identity, managed, ledger, current, sourceFacts, target, rowAcquisition, rows, locate, charge, capture, issuer) =>
  #|   site.readKeyed(source, prepared, acquisition, request, identity, managed, ledger, current, sourceFacts, target, rowAcquisition, rows, locate, charge, capture, issuer)

///|
extern "js" fn NodeConfiguredHttpsSiteKeyedOutcome::read_fields(
  self : Self,
  captured : (@rows.RowKeyedSourceCapture, () -> Bool) -> @installed_host.NativeLocalSiteKeyedOutcome,
  captured_async : (@rows.RowKeyedSourceCapture, () -> @js_async.Promise[Bool]) -> @installed_host.NativeLocalSiteKeyedOutcome,
  refused : (() -> Bool, Bool) -> @installed_host.NativeLocalSiteKeyedOutcome,
  recovering : (() -> @js_async.Promise[Bool]) -> @installed_host.NativeLocalSiteKeyedOutcome,
) -> @installed_host.NativeLocalSiteKeyedOutcome =
  #| (outcome, captured, capturedAsync, refused, recovering) => {
  #|   if (outcome.capture !== undefined) {
  #|     return outcome.closeAsync === undefined ? captured(outcome.capture, outcome.close)
  #|       : capturedAsync(outcome.capture, outcome.closeAsync);
  #|   }
  #|   if (outcome.recover !== undefined) return recovering(outcome.recover);
  #|   return refused(outcome.close, outcome.stopped);
  #| }

///|
extern "js" fn NodeConfiguredHttpsSite::read_original(
  self : Self,
  source_ref : String,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  occurrence : Int32,
  stage : Int32,
  input : Int32,
  task : Int32,
  managed : @client.ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  current : () -> Bool,
  source_facts : (@client.ClientInstalledOriginalSourceRead) -> Result[
    FixedArray[String],
    String,
  ],
) -> @js_async.Promise[NodeConfiguredHttpsSiteOutcome] = "(owner, source, prepared, request, occurrence, stage, input, task, managed, ledger, current, sourceFacts) => owner.read(source, {preparedProgram: prepared}, request, {task:occurrence, stage, input, computeTask:task}, managed, ledger, current, sourceFacts)"

///|
extern "js" fn NodeConfiguredHttpsSite::read_effect_original(
  self : Self,
  source_ref : String,
  prepared : @host.PreparedClientEffectComputation,
  request : @host.ClientRequestIdentity,
  occurrence : Int32,
  stage : Int32,
  input : Int32,
  task : Int32,
  managed : @client.ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  current : () -> Bool,
  source_facts : () -> Result[FixedArray[String], String],
) -> @js_async.Promise[NodeConfiguredHttpsSiteOutcome] = "(owner, source, prepared, request, occurrence, stage, input, task, managed, ledger, current, sourceFacts) => owner.read(source, {preparedEffect: prepared}, request, {task:occurrence, stage, input, computeTask:task}, managed, ledger, current, sourceFacts)"

///|
extern "js" fn NodeConfiguredHttpsSiteOutcome::read_fields(
  self : Self,
  captured : (@rows.RowSourceCapture, () -> Bool) -> @installed_host.NativeLocalSiteReadOutcome,
  refused : (() -> Bool, Bool, String, String) -> @installed_host.NativeLocalSiteReadOutcome,
  recovering : (() -> @js_async.Promise[Bool], String, String) -> @installed_host.NativeLocalSiteReadOutcome,
) -> @installed_host.NativeLocalSiteReadOutcome =
  #| (outcome, captured, refused, recovering) => {
  #|   if (outcome.capture !== undefined) return captured(outcome.capture, outcome.close);
  #|   const refusal = outcome.refusal;
  #|   const kind = typeof refusal?.kind === 'string' ? refusal.kind : '';
  #|   const message = kind === 'row_limit' && typeof refusal.message === 'string' ? refusal.message : '';
  #|   if (outcome.recover !== undefined) return recovering(outcome.recover, kind, message);
  #|   return refused(outcome.close, outcome.stopped, kind, message);
  #| }

///|
extern "js" fn observe_site_physical_close(
  close : () -> @js_async.Promise[Bool],
  observe : (Bool) -> Unit,
) -> Unit =
  #| (close, observe) => { Promise.resolve().then(close).then(observe, () => observe(false)); }

///|
priv enum SitePhysicalClose {
  ReadyToClose
  Closing
  Returned
}

///|
fn retry_site_physical_close(
  close : () -> @js_async.Promise[Bool],
) -> () -> Bool {
  let state = Ref(ReadyToClose)
  () => {
    match state.val {
      Returned => true
      Closing => false
      ReadyToClose => {
        state.val = Closing
        observe_site_physical_close(close, confirmed => {
          state.val = if confirmed { Returned } else { ReadyToClose }
        })
        false
      }
    }
  }
}

///|
fn NodeConfiguredHttpsSiteOutcome::observe(
  self : Self,
) -> @installed_host.NativeLocalSiteReadOutcome {
  let refused = (close, stopped, kind, message) => @installed_host.NativeLocalSiteReadOutcome::{
    capture: None,
    close,
    stopped,
    failure: @installed_host.admit_native_local_source_read_failure(
      kind, message,
    ),
  }
  self.read_fields(
    (capture, close) => {
      capture: Some(capture),
      close,
      stopped: false,
      failure: None,
    },
    refused,
    (recover, kind, message) => {
      refused(retry_site_physical_close(recover), false, kind, message)
    },
  )
}

///|
fn configured_https_source_account(
  original : AuthorizationAccount?,
) -> @authorization.AdmittedAccountConfiguration? {
  match original {
    Some({ state: Admitted(account), .. }) => Some(account)
    _ => None
  }
}

///|
fn NodeConfiguredHttpsSite::physical_ports(
  self : Self,
) -> @installed_host.NativeLocalSiteSources? {
  guard self.supplied() else { return None }
  Some({
    describe: source => {
      let original = self.describe_original(source)
      guard original.supplied() else { return None }
      Some(
        original.profile_fields(
          (
            connection,
            account,
            declaration,
            input_limits,
            transfer_bytes,
            execution_bytes,
          ) => {
            connection,
            account: configured_https_source_account(account),
            declaration,
            provider: None,
            listing_report: None,
            input_limits,
            transfer_bytes,
            execution_bytes,
          },
          (
            connection,
            account,
            declaration,
            capacity,
            listing,
            input_limits,
            transfer_bytes,
            execution_bytes,
          ) => {
            connection,
            account: configured_https_source_account(account),
            declaration,
            provider: if listing {
              None
            } else {
              Some(capacity)
            },
            listing_report: if listing {
              Some(capacity)
            } else {
              None
            },
            input_limits,
            transfer_bytes,
            execution_bytes,
          },
        ),
      )
    },
    read: async fn(input) noraise {
      let { source, occurrence, identity, owner, ledger, current, .. } = input
      let observed = match occurrence {
        QuerySourceRead(prepared, slot) =>
          self.read_original(
            source,
            prepared,
            identity,
            slot.occurrence,
            slot.subject.stage,
            slot.subject.input,
            slot.task,
            owner,
            ledger,
            current,
            configured_https_source_facts,
          )
        EffectSourceRead(prepared, index, (stage, input, task), requirement) =>
          self.read_effect_original(
            source,
            prepared,
            identity,
            index,
            stage,
            input,
            task,
            owner,
            ledger,
            current,
            () => {
              match
                @planning.query_requirement_source_evidence_facts(requirement) {
                Some(value) =>
                  Ok(@planning.query_source_evidence_fact_values_fixed(value))
                None => Err("CheckedSourceEvidenceFactsUnavailable")
              }
            },
          )
      }
      let original = observed.wait() catch {
        _ =>
          return {
            capture: None,
            close: () => false,
            stopped: false,
            failure: None,
          }
      }
      original.observe()
    },
    read_keyed: async fn(input) noraise {
      let original = self
        .read_keyed_original(
          input.source,
          input.prepared,
          input.acquisition,
          input.request,
          input.request_identity,
          input.managed,
          input.ledger,
          input.current,
          configured_https_keyed_source_facts,
          () => configured_https_keyed_target(input),
          () => configured_https_keyed_row_acquisition(input),
          configured_https_original_keyed_rows(),
          () => @js_async.Promise::from_async(async fn() { (input.locate)() }),
          input.charge_verification,
          input.capture_content,
          input.issuer,
        )
        .wait() catch {
          _ => return { capture: None, close: () => false, stopped: false, }
        }
      original.read_fields(
        (capture, close) => { capture: Some(capture), close, stopped: false, },
        (capture, close) => {
          capture: Some(capture),
          close: retry_site_physical_close(close),
          stopped: false,
        },
        (close, stopped) => { capture: None, close, stopped, },
        recover => {
          capture: None,
          close: retry_site_physical_close(recover),
          stopped: false,
        },
      )
    },
  })
}

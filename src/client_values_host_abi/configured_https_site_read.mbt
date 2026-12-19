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
  convert : (String, @rows.RowDeclaration, @rows.RowInputLimits, Int64, Int64) -> @installed_host.NativeLocalSiteProfile,
  convert_capacity : (
    String,
    @rows.RowDeclaration,
    @execution.ExecutionCapacity,
    Bool,
    @rows.RowInputLimits,
    Int64,
    Int64,
  ) -> @installed_host.NativeLocalSiteProfile,
) -> @installed_host.NativeLocalSiteProfile =
  #| (profile, convert, convert_capacity) => {
  #|   const {connection, declaration, provider, listing_report, input_limits, transfer_bytes, execution_bytes} = profile
  #|   if (provider !== undefined) return convert_capacity(connection, declaration, provider, false, input_limits, transfer_bytes, execution_bytes)
  #|   if (listing_report !== undefined) return convert_capacity(connection, declaration, listing_report, true, input_limits, transfer_bytes, execution_bytes)
  #|   return convert(connection, declaration, input_limits, transfer_bytes, execution_bytes)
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
  locate : () -> @js_async.Promise[Result[String, String]],
  charge : (Int32) -> Result[Unit, String],
  capture_content : (Bytes, String, String, String) -> Result[String, String],
  issuer : @values.ReferenceIssuer,
) -> @js_async.Promise[NodeConfiguredHttpsSiteKeyedOutcome] =
  #| (site, source, prepared, acquisition, request, identity, managed, ledger, current, sourceFacts, locate, charge, capture, issuer) =>
  #|   site.readKeyed(source, prepared, acquisition, request, identity, managed, ledger, current, sourceFacts, locate, charge, capture, issuer)

///|
extern "js" fn NodeConfiguredHttpsSiteKeyedOutcome::read_fields(
  self : Self,
  captured : (
    @rows.RowKeyedSourceCapture,
    () -> @js_async.Promise[Bool],
    () -> @js_async.Promise[Bool],
  ) -> @installed_host.NativeLocalSiteKeyedOutcome,
  refused : (() -> Bool, Bool) -> @installed_host.NativeLocalSiteKeyedOutcome,
  recovering : (() -> @js_async.Promise[Bool]) -> @installed_host.NativeLocalSiteKeyedOutcome,
) -> @installed_host.NativeLocalSiteKeyedOutcome =
  #| (outcome, captured, refused, recovering) => {
  #|   if (outcome.capture !== undefined) return captured(outcome.capture, outcome.current, outcome.close);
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
) -> @js_async.Promise[NodeConfiguredHttpsSiteOutcome] = "(owner, source, prepared, request, occurrence, stage, input, task, managed, ledger, current, sourceFacts) => owner.read(source, prepared, request, {task:occurrence, stage, input, computeTask:task}, managed, ledger, current, sourceFacts)"

///|
extern "js" fn NodeConfiguredHttpsSiteOutcome::read_fields(
  self : Self,
  captured : (@rows.RowSourceCapture, () -> Bool) -> @installed_host.NativeLocalSiteReadOutcome,
  refused : (() -> Bool, Bool) -> @installed_host.NativeLocalSiteReadOutcome,
  recovering : (() -> @js_async.Promise[Bool]) -> @installed_host.NativeLocalSiteReadOutcome,
) -> @installed_host.NativeLocalSiteReadOutcome =
  #| (outcome, captured, refused, recovering) => {
  #|   if (outcome.capture !== undefined) return captured(outcome.capture, outcome.close);
  #|   if (outcome.recover !== undefined) return recovering(outcome.recover);
  #|   return refused(outcome.close, outcome.stopped);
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
            declaration,
            input_limits,
            transfer_bytes,
            execution_bytes,
          ) => {
            connection,
            declaration,
            provider: None,
            listing_report: None,
            input_limits,
            transfer_bytes,
            execution_bytes,
          },
          (
            connection,
            declaration,
            capacity,
            listing,
            input_limits,
            transfer_bytes,
            execution_bytes,
          ) => {
            connection,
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
    read: async fn(
      source,
      prepared,
      request,
      slot,
      managed,
      ledger,
      current,
    ) noraise {
      let original = self
        .read_original(
          source,
          prepared,
          request,
          slot.occurrence,
          slot.subject.stage,
          slot.subject.input,
          slot.task,
          managed,
          ledger,
          current,
          configured_https_source_facts,
        )
        .wait() catch {
          _ => return { capture: None, close: () => false, stopped: false, }
        }
      original.read_fields(
        (capture, close) => { capture: Some(capture), close, stopped: false, },
        (close, stopped) => { capture: None, close, stopped, },
        recover => {
          capture: None,
          close: retry_site_physical_close(recover),
          stopped: false,
        },
      )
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
          () => @js_async.Promise::from_async(async fn() { (input.locate)() }),
          input.charge_verification,
          input.capture_content,
          input.issuer,
        )
        .wait() catch {
          _ =>
            return {
              capture: None,
              current: None,
              close: () => false,
              stopped: false,
            }
        }
      original.read_fields(
        (capture, current, close) => {
          capture: Some(capture),
          current: Some(async fn() noraise {
            current().wait() catch {
              _ => false
            }
          }),
          close: retry_site_physical_close(close),
          stopped: false,
        },
        (close, stopped) => { capture: None, current: None, close, stopped, },
        recover => {
          capture: None,
          current: None,
          close: retry_site_physical_close(recover),
          stopped: false,
        },
      )
    },
  })
}

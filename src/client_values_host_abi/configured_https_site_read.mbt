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
extern "js" fn NodeConfiguredHttpsSite::supplied(self : Self) -> Bool =
  #| value => value !== undefined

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
  convert : (@rows.RowDeclaration, @rows.RowInputLimits, Int64, Int64) -> @installed_host.NativeLocalSiteProfile,
  convert_provider : (
    @rows.RowDeclaration,
    @execution.ExecutionCapacity,
    @rows.RowInputLimits,
    Int64,
    Int64,
  ) -> @installed_host.NativeLocalSiteProfile,
) -> @installed_host.NativeLocalSiteProfile =
  #| (profile, convert, convert_provider) => profile.provider === undefined
  #|   ? convert(profile.declaration, profile.input_limits, profile.transfer_bytes, profile.execution_bytes)
  #|   : convert_provider(profile.declaration, profile.provider, profile.input_limits, profile.transfer_bytes, profile.execution_bytes)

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
) -> @js_async.Promise[NodeConfiguredHttpsSiteOutcome] = "(owner, source, prepared, request, occurrence, stage, input, task, managed, ledger, current) => owner.read(source, prepared, request, {task:occurrence, stage, input, computeTask:task}, managed, ledger, current)"

///|
extern "js" fn NodeConfiguredHttpsSiteOutcome::read_fields(
  self : Self,
  captured : (@rows.RowSourceCapture, () -> Bool) -> @installed_host.NativeLocalSiteReadOutcome,
  refused : (() -> Bool, Bool) -> @installed_host.NativeLocalSiteReadOutcome,
) -> @installed_host.NativeLocalSiteReadOutcome =
  #| (outcome, captured, refused) => outcome.capture === undefined
  #|   ? refused(outcome.close, outcome.stopped)
  #|   : captured(outcome.capture, outcome.close)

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
          (declaration, input_limits, transfer_bytes, execution_bytes) => {
            declaration,
            provider: None,
            input_limits,
            transfer_bytes,
            execution_bytes,
          },
          (declaration, provider, input_limits, transfer_bytes, execution_bytes) => {
            declaration,
            provider: Some(provider),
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
        )
        .wait() catch {
          _ => return { capture: None, close: () => false, stopped: false, }
        }
      original.read_fields(
        (capture, close) => { capture: Some(capture), close, stopped: false, },
        (close, stopped) => { capture: None, close, stopped, },
      )
    },
  })
}

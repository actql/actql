///|
/// The installed Node Site lends its existing physical reader to the checked
/// Source occurrence. The shared Work owns selection and Run state.
#external
pub type NodeConfiguredHttpsSite

///|
extern "js" fn NodeConfiguredHttpsSite::describe_original(
  self : Self,
  source_ref : String,
) -> @installed_host.NativeLocalSiteProfile? = "(owner, source) => owner.describe(source)"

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
) -> @js_async.Promise[@installed_host.NativeLocalSiteReadOutcome] = "(owner, source, prepared, request, occurrence, stage, input, task, managed, ledger, current) => owner.read(source, prepared, request, {task:occurrence, stage, input, computeTask:task}, managed, ledger, current)"

///|
fn NodeConfiguredHttpsSite::physical_ports(
  self : Self,
) -> @installed_host.NativeLocalSiteSources {
  {
    describe: source => self.describe_original(source),
    read: async fn(
      source,
      prepared,
      request,
      slot,
      managed,
      ledger,
      current,
    ) noraise {
      self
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
        _ => { capture: None, close: () => false, stopped: false, }
      }
    },
  }
}

///|
type SlackPagePlan = () -> (String, String, FixedArray[FixedArray[String]])

///|
#external
pub type SlackListExecution

///|
priv enum SlackListExecutionIssue {
  Invalid(String)
  Physical(@journal.HostError)
}

///|
extern "js" fn visit_slack_list_page(
  visit : (SlackPagePlan) -> @js_async.Promise[Unit],
  plan : SlackPagePlan,
  done : (Unit) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(visit, plan, done, refused) => Promise.resolve().then(() => visit(plan)).then(done, refused)

///|
extern "js" fn completed_slack_list() -> SlackListExecution =
  #|() => ({ok: true})

///|
extern "js" fn refused_slack_list(code : String) -> SlackListExecution =
  #|code => ({ok: false, cause: Object.assign(new Error(code), {code})})

///|
extern "js" fn failed_slack_list(
  cause : @journal.HostError,
) -> SlackListExecution =
  #|cause => ({ok: false, cause})

///|
/// Continue only after the installed reader has acknowledged the current
/// physical child. The Node callback receives a single request builder so
/// its existing projection owner runs construction under the same charge.
#export_name("slackRunList")
pub fn slack_run_list(
  read : SlackListRead,
  visit : (SlackPagePlan) -> @js_async.Promise[Unit],
) -> @js_async.Promise[SlackListExecution] {
  @js_async.Promise::from_async(() => {
    guard read.phase is Ready(_) else {
      return refused_slack_list("InvalidInstalledSlackRead")
    }
    let result = @http.drive_http_pages(
      _ => {
        match read.phase {
          Ready(cursor) =>
            slack_list_request_size(read)
            .map(size => Some((size, cursor)))
            .map_err(code => Invalid(code))
          Finished => Ok(None)
          Observing | AwaitingIdentity =>
            Err(Invalid("InvalidInstalledSlackRead"))
        }
      },
      async fn(request, _) {
        let (size, cursor) = request
        read.phase = Observing
        @journal.await_host(
          (done, refused) => {
            visit_slack_list_page(
              visit,
              () => slack_list_request(read, size, cursor),
              done,
              refused,
            )
          },
          cause => Physical(cause),
          Invalid("InvalidInstalledSlackRead"),
        )
      },
    )
    match result {
      Ok(_) => completed_slack_list()
      Err(Invalid(code)) => refused_slack_list(code)
      Err(Physical(cause)) => failed_slack_list(cause)
    }
  })
}

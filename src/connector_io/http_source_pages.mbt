///|
pub(all) enum HttpSourcePagesIssue[Issue] {
  Host(Issue)
  ResponseLimit
}

///|
pub(all) struct HttpSourcePageObservation[Issue] {
  verb : Method
  status : Int32
  retry_after : CredentialObservedHeader?
  observed_at_ms : Int64
  authorised_until_ms : Int64
  consume : async () -> Result[Bool, Issue] noraise
  acknowledge_retry : async () -> Result[Unit, Issue] noraise
}

///|
/// A retry uses a fresh authorised physical occurrence and keeps the same
/// logical page. Only a consumed successful observation advances the page.
pub async fn[Issue] drive_http_source_pages(
  max_responses : Int32,
  exchange : async (Int32, Int32) -> Result[
    HttpSourcePageObservation[Issue],
    Issue,
  ] noraise,
  wait : async (Int64) -> Result[Unit, Issue] noraise,
) -> Result[Unit, HttpSourcePagesIssue[Issue]] noraise {
  let mut completed = false
  let mut page = 0
  drive_http_pages_noraise(
    attempt => {
      if completed {
        Ok(None)
      } else if attempt >= max_responses {
        Err(ResponseLimit)
      } else {
        Ok(Some(attempt))
      }
    },
    async fn(attempt, _) noraise {
      let reply = match exchange(attempt, page) {
        Ok(reply) => reply
        Err(issue) => return Err(Host(issue))
      }
      let remaining = if reply.observed_at_ms >= 0L &&
        reply.authorised_until_ms > reply.observed_at_ms {
        reply.authorised_until_ms - reply.observed_at_ms
      } else {
        0L
      }
      let decision = if reply.verb is Get && reply.retry_after is Some(header) {
        choose_http_retry(
          ReadOnly,
          Received(reply.status),
          {
            remaining_attempts: max_responses - attempt - 1,
            remaining_ms: remaining,
            observed_at_ms: reply.observed_at_ms,
            transient_delay_ms: 0L,
            retryable_read_statuses: [],
            retry_lost_read_reply: false,
          },
          headers=[header],
        )
      } else {
        ReturnObservation
      }
      match decision {
        RetryAfter(delay) => {
          match (reply.acknowledge_retry)() {
            Ok(_) => ()
            Err(issue) => return Err(Host(issue))
          }
          wait(delay).map_err(issue => Host(issue))
        }
        ReturnObservation | ReconcileOriginal =>
          match (reply.consume)() {
            Ok(done) => {
              completed = done
              page += 1
              Ok(())
            }
            Err(issue) => Err(Host(issue))
          }
      }
    },
  )
}

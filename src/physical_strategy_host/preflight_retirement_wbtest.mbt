///|
test "strategy preflight retirement retries only unfinished work and preserves the first close refusal" {
  let owner : StrategyPreflightCleanup[String] = begin_strategy_preflight_cleanup()
  let trace : Array[String] = []
  let mut output_refused = true
  let mut site_pending = true
  let mut usage_isolated = false
  let ports : StrategyPreflightCleanupPorts[String] = {
    stop: () => {
      trace.push("stop")
      Ok(())
    },
    close_outputs: () => {
      trace.push("outputs")
      if output_refused {
        Err("original output refusal")
      } else {
        Ok(())
      }
    },
    site_pending: () => {
      trace.push("site")
      Ok(site_pending)
    },
    retry_site: () => {
      trace.push("retry site")
      Ok(())
    },
    usage_pending: () => {
      trace.push("usage")
      Ok(true)
    },
    usage_isolated: () => {
      trace.push("isolation")
      Ok(usage_isolated)
    },
    pending_error: issue => {
      match issue {
        SiteCleanupPending => "site cleanup pending"
        SetupCleanupPending => "setup cleanup pending"
      }
    },
    release: () => trace.push("release"),
  }
  assert_eq(strategy_preflight_cleanup_status(owner), (true, None))
  assert_eq(
    close_strategy_preflight_cleanup(owner, ports),
    Err("original output refusal"),
  )
  output_refused = false
  assert_eq(
    close_strategy_preflight_cleanup(owner, ports),
    Err("original output refusal"),
  )
  assert_eq(trace, ["stop", "outputs"])
  assert_eq(
    retry_strategy_preflight_cleanup(owner, ports),
    Err("site cleanup pending"),
  )
  assert_eq(
    strategy_preflight_cleanup_status(owner),
    (true, Some("site cleanup pending")),
  )
  assert_eq(
    close_strategy_preflight_cleanup(owner, ports),
    Err("original output refusal"),
  )
  site_pending = false
  assert_eq(
    retry_strategy_preflight_cleanup(owner, ports),
    Err("setup cleanup pending"),
  )
  usage_isolated = true
  assert_eq(retry_strategy_preflight_cleanup(owner, ports), Ok(()))
  assert_eq(close_strategy_preflight_cleanup(owner, ports), Ok(()))
  assert_eq(retry_strategy_preflight_cleanup(owner, ports), Ok(()))
  assert_eq(strategy_preflight_cleanup_status(owner), (false, None))
  assert_eq(trace, [
    "stop", "outputs", "outputs", "site", "retry site", "site", "site", "usage",
    "isolation", "site", "usage", "isolation", "release",
  ])
}

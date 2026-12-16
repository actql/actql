///|
extern "js" fn exercise_strategy_preflight_owner(
  reject : (JsStrategyPreflightPorts) -> Unit,
) -> Bool =
  #|reject => {
  #|  const trace = [], primary = {}, stopFailure = Object.freeze({});
  #|  let retryStop = false, sitePending = true, outstanding = true, owner;
  #|  const refusal = action => {
  #|    try { action(); } catch (cause) { return cause; }
  #|    throw new Error('Expected the exact preflight refusal');
  #|  };
  #|  const failure = refusal(() => reject({
  #|    primary,
  #|    retain(value) { trace.push('retain'); owner = value; },
  #|    stop() { trace.push('stop'); if (!retryStop) throw stopFailure; },
  #|    closeOutputs() { trace.push('outputs'); },
  #|    siteStatus() { trace.push('site'); return {pending: sitePending}; },
  #|    retrySite() { trace.push('retry site'); },
  #|    usagePending() { trace.push('usage'); return outstanding; },
  #|    usageIsolated() { trace.push('isolation'); return false; },
  #|    clearActive() { trace.push('clear'); },
  #|    rememberRetirement() { trace.push('retired'); },
  #|    pendingError(code) { return new Error(code); },
  #|    originalFailure() { return {primary, cleanupErrors: []}; },
  #|  }));
  #|  if (failure.primary !== primary || failure.cleanupHandle !== owner ||
  #|      failure.cleanupErrors[0] !== stopFailure || owner.status().errors[0] !== stopFailure) return false;
  #|  retryStop = true;
  #|  const blockedSite = refusal(() => owner.retry());
  #|  if (blockedSite.message !== 'ExecutionSiteCleanupPending' || owner.status().errors[0] !== blockedSite ||
  #|      refusal(() => owner.close()) !== stopFailure) return false;
  #|  sitePending = false;
  #|  const blockedUsage = refusal(() => owner.cleanup());
  #|  if (blockedUsage.message !== 'PublicationPreflightCleanupPending' || !owner.cleanupPending() ||
  #|      refusal(() => owner.close()) !== stopFailure) return false;
  #|  outstanding = false;
  #|  const released = owner.retry();
  #|  owner.close();
  #|  return !released.pending && released.errors.length === 0 && owner.cleanup() === true &&
  #|    trace.join('|') === 'retain|stop|stop|outputs|site|retry site|site|site|usage|isolation|site|usage|clear|retired';
  #|}

///|
test "compiled Strategy preflight keeps callback order and the first close failure across retries" {
  assert_true(exercise_strategy_preflight_owner(reject_strategy_preflight_js))
}

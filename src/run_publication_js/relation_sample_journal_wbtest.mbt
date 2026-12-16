///|
extern "js" fn relation_sample_journal_contrast(
  install : (JsRelationSampleJournalPorts) -> JsRelationSampleJournalScope,
) -> Bool =
  #|(install) => {
  #|  const prefix = {}, reply = {};
  #|  let ticket;
  #|  let rejectResult = false;
  #|  let visits = 0, resultChecks = 0;
  #|  const fail = (message) => { throw new Error(message); };
  #|  const check = (condition, message) => { if (!condition) fail(message); };
  #|  const refused = (act, message) => {
  #|    try { act(); } catch (cause) {
  #|      check(cause?.message === message, String(cause));
  #|      return cause;
  #|    }
  #|    return fail('Expected ' + message);
  #|  };
  #|  const scope = install({
  #|    visit(actual, current, accept) {
  #|      check(actual === prefix, 'changed prefix');
  #|      visits++;
  #|      if (current()) {
  #|        accept('generation', 'capture', 'emission', 'reference', 'relation', current, 20);
  #|        check(accept('', '', '', '', '', current, 0) === false, 'entered twice');
  #|      }
  #|      return reply;
  #|    },
  #|    checkResult(actual, code) {
  #|      check(actual === reply && code === 'RunHostRelationSampleJournalRejected', 'changed result check');
  #|      resultChecks++;
  #|      if (rejectResult) fail('original result refusal');
  #|    },
  #|  });
  #|  const consume = (original) => {
  #|    ticket = original;
  #|    check(Object.isFrozen(ticket) && Object.keys(ticket).length === 0, 'ticket carries evidence');
  #|    const foreign = refused(() => scope.visitAdoption({}, () => {}), 'ClientRelationSampleForeignLoan');
  #|    check(foreign.code === 'ClientRelationSampleForeignLoan', 'changed foreign code');
  #|    refused(() => scope.withAdoption(prefix, () => true, () => {}), 'ClientRelationSampleVisitUnavailable');
  #|    const observed = scope.visitAdoption(ticket, (loan) => {
  #|      check(loan.ticket === original && loan.fundedBytes === 20 && loan.consumed === true, 'changed loan');
  #|      check(loan.generation === 'generation' && loan.emission === 'emission' && loan.capture === 'capture'
  #|        && loan.reference === 'reference' && loan.relation === 'relation' && loan.current(), 'changed evidence');
  #|      return reply;
  #|    });
  #|    check(observed === reply, 'changed consumer result');
  #|    refused(() => scope.visitAdoption(ticket, () => {}), 'ClientRelationSampleForeignLoan');
  #|  };
  #|  scope.withAdoption(prefix, () => true, consume);
  #|  refused(() => scope.visitAdoption(ticket, () => {}), 'ClientRelationSampleForeignLoan');
  #|  refused(() => scope.withAdoption(prefix, () => false, () => fail('unauthorized consumer')),
  #|    'ClientRelationSampleVisitUnavailable');
  #|  refused(() => scope.withAdoption(prefix, () => true, () => {}), 'ClientRelationSampleVisitUnconsumed');
  #|  refused(() => scope.withAdoption(prefix, () => true, () => Promise.reject(new Error('async consumer'))),
  #|    'ClientRelationSampleVisitMustBeSynchronous');
  #|  let lostOriginal = true;
  #|  try { scope.withAdoption(prefix, () => { throw null; }, () => fail('unauthorized consumer')); }
  #|  catch (cause) { lostOriginal = cause !== null; }
  #|  check(!lostOriginal, 'changed primary failure');
  #|  rejectResult = true;
  #|  refused(() => scope.withAdoption(prefix, () => true, consume), 'original result refusal');
  #|  rejectResult = false;
  #|  scope.withAdoption(prefix, () => true, consume);
  #|  return visits === 7 && resultChecks === 4;
  #|}

///|
test "Relation Sample Journal loans expire on every exit and preserve the original refusal" {
  assert_true(
    relation_sample_journal_contrast(relation_sample_journal_scope_js),
  )
}

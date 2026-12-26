///|
extern "js" fn evaluation_fixture(mode : String) -> InstalledLocalOptions =
  #| mode => {
  #|   const target = ['risk','review'];
  #|   const inferEvidence = {target, destination:'local:test', maxBytes:65536,
  #|     kind:'typed-input',authorizeCapture:async scope=>{
  #|       if (mode==='reject') throw 0;
  #|       if (mode==='invalid') return 'yes';
  #|       return scope.runId === 'current';
  #|     },sink:{capture:async()=>({status:'complete'}),record:async()=>{}}};
  #|   if (mode==='getter') Object.defineProperty(target,'0',{get(){throw 0;}});
  #|   if (mode==='duplicate') target.push('risk');
  #|   if (mode==='empty') target.length=0;
  #|   if (mode==='limit') inferEvidence.maxBytes=1048577;
  #|   if (mode==='unknown') inferEvidence.kind='full';
  #|   return {mode:'local',installation:{inferEvidence}};
  #| }

///|
async test "evidence validates named targets without reading getters and requires explicit asynchronous consent" {
  for mode in ["getter", "duplicate", "empty", "limit", "unknown"] {
    assert_true(
      client_admit_installed_local_options(evaluation_fixture(mode))
      is Err(("InvalidInferEvidenceConfiguration", _)),
    )
  }
  for mode in ["allow", "invalid", "reject"] {
    guard client_admit_installed_local_options(evaluation_fixture(mode))
      is Ok({ evaluation: Some(selected), .. }) else {
      abort("missing evaluation")
    }
    assert_eq(selected.allowed({ "runId": "current" }), mode == "allow")
    assert_false(selected.allowed({ "runId": "different" }))
  }
}

///|
extern "js" fn evaluation_overlap_sink(
  record : (String) -> Unit,
) -> InstalledLocalOptions =
  #| record => ({
  #|   target: 'risk', destination: 'local:test', kind: 'typed-input', maxBytes: 65536,
  #|   authorizeCapture: () => true,
  #|   sink: {capture: () => ({status: 'complete'}),
  #|          record: receipt => record(JSON.stringify(receipt))}
  #| })

///|
async test "overlapping Runs record both manifests and retain the original capture owner" {
  let capture_entered = @async.Semaphore::Semaphore(1, initial_value=0)
  let release_capture = @async.Semaphore::Semaphore(1, initial_value=0)
  let receipts : Array[String] = []
  let evaluation = installed_evaluation(
    evaluation_overlap_sink(wire => receipts.push(wire)),
  ).unwrap()
  let first_subject : Json = { "runDefinitionCid": "first" }
  let second_subject : Json = { "runDefinitionCid": "second" }
  @async.with_task_group(group => {
    let first = group.spawn(() => {
      evaluation.record_publication(first_subject, "risk", owns_capture => {
        assert_true(owns_capture) catch {
          _ => abort("first capture must own the sink")
        }
        capture_entered.release()
        release_capture.acquire()
        { "status": "complete" }
      })
    })
    capture_entered.acquire()
    evaluation.record_publication(second_subject, "risk", owns_capture => {
      assert_false(owns_capture) catch {
        _ => abort("second capture must keep the original owner")
      }
      { "status": "incomplete", "reason": "RequiredEvidenceUnavailable" }
    })
    assert_true(evaluation.pending)
    release_capture.release()
    first.wait()
  })
  assert_false(evaluation.pending)
  assert_eq(receipts.length(), 2)
  let incomplete : Json = {
    "subject": second_subject,
    "target": "risk",
    "manifest": {
      "status": "incomplete",
      "reason": "RequiredEvidenceUnavailable",
    },
  }
  assert_eq(@json.parse(receipts[0]), incomplete)
  let complete : Json = {
    "subject": first_subject,
    "target": "risk",
    "manifest": { "status": "complete" },
  }
  assert_eq(@json.parse(receipts[1]), complete)
}

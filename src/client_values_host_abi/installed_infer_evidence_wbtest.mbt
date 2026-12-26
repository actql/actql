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

///|
fn client_admit_installed_local_options(
  options : InstalledLocalOptions,
) -> Result[InstalledLocalOptionsSelection, (String, String)] {
  client_admit_installed_local_options_with_host(
    options, evaluation_fixture_is_proxy,
  )
}

///|
extern "js" fn evaluation_fixture_is_proxy(
  answer : InstalledLocalOptions,
) -> Bool =
  #| answer => process.getBuiltinModule('node:util').types.isProxy(answer)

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
    evaluation_fixture_is_proxy,
  ).unwrap()
  let first_subject : Json = { "runDefinitionCid": "first" }
  let second_subject : Json = { "runDefinitionCid": "second" }
  @async.with_task_group(group => {
    let first = group.spawn(() => {
      evaluation.record_publication(first_subject, "risk", (
        owns_capture,
        record,
      ) => {
        assert_true(owns_capture) catch {
          _ => abort("first capture must own the sink")
        }
        capture_entered.release()
        release_capture.acquire()
        ignore(record({ "status": "complete" }))
      })
    })
    capture_entered.acquire()
    evaluation.record_publication(second_subject, "risk", (owns_capture, record) => {
      assert_false(owns_capture) catch {
        _ => abort("second capture must keep the original owner")
      }
      ignore(
        record({
          "status": "incomplete",
          "reason": "RequiredEvidenceUnavailable",
        }),
      )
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

///|
extern "js" fn evaluation_capture_fixture(
  mode : String,
  expire : () -> Unit,
  authorize : () -> Unit,
) -> InstalledLocalOptions =
  #| (mode,expire,authorize) => {
  #|   let calls = 0;
  #|   return {mode:"local", installation:{inferEvidence:{target:"risk", destination:"local:test",kind:"usage",maxBytes:4096,
  #|     authorizeCapture:()=>{authorize(); return true}, sink:{async record(){}, async capture(){
  #|       await Promise.resolve();
  #|       if (++calls === 1) {
  #|         if (mode === "revoked") expire();
  #|         if (mode === "proxy") return new Proxy({status:"complete"},{
  #|           get(target,key){if(key === "status") expire(); return Reflect.get(target,key)},
  #|           getPrototypeOf(target){expire(); return Reflect.getPrototypeOf(target)},
  #|           getOwnPropertyDescriptor(target,key){expire(); return Reflect.getOwnPropertyDescriptor(target,key)}
  #|         });
  #|         if (mode === "hidden") return Object.defineProperty({}, "status", {value:"complete"});
  #|         if (mode === "accessor") return {get status(){return "complete"}};
  #|         if (mode === "throw") throw 0;
  #|         if (mode === "failed") return {status:"incomplete"};
  #|       }
  #|       return {status:"complete"};
  #|     }}}}};
  #| }

///|
async test "capture checks current after await and accepts only enumerable data status per item" {
  for mode in ["revoked", "proxy", "hidden", "accessor", "throw", "failed"] {
    let live = Ref(true)
    let calls = Ref(0)
    let permission = Ref(None)
    let evaluation = client_admit_installed_local_options(
      evaluation_capture_fixture(mode, () => live.val = false, () => {
        calls.val += 1
      }),
    ).unwrap().evaluation.unwrap()
    let scope : Json = {
      "calls": [{ "attemptCid": "a" }, { "attemptCid": "b" }],
    }
    assert_true(
      evaluation.authorize_item(scope, permission, () => live.val) is Authorized,
    )
    let first = evaluation.capture_item(Json::null(), () => live.val, _ => ())
    let next = match
      evaluation.authorize_item(scope, permission, () => live.val) {
      Authorized =>
        evaluation.capture_item(Json::null(), () => live.val, _ => ())
      other => other
    }
    assert_eq(calls.val, 1)
    if mode == "revoked" {
      assert_true(first is Denied && next is Denied)
    } else {
      assert_true(first is CaptureIncomplete && next is CaptureComplete)
    }
  }
}

///|
extern "js" fn evaluation_full_fixture(mode : String) -> InstalledLocalOptions =
  #| mode => {
  #|   const digest = async bytes => "sha256:" + Buffer.from(await globalThis.crypto.subtle.digest("SHA-256",bytes)).toString("hex");
  #|   const canonical = obj => JSON.stringify(obj, (_,v) => v && typeof v === "object" ?
  #|     Object.fromEntries(Object.keys(v).sort().map(k=>[k,v[k]])) : v);
  #|   return {mode:"local",installation:{inferEvidence:{target:"risk",destination:"local:test",maxBytes:4096,
  #|     authorizeCapture:()=>true,sink:{async record(){},async capture({subject,attemptCid,original,policy,wires}){
  #|       const references = {};
  #|       for(const [part,wire] of Object.entries(wires)){
  #|         const bytes = Buffer.from(wire);
  #|         const body = {version:"evaluation-evidence-reference/0.1",kind:"model_capture",part,subject,
  #|           attemptCid: mode==="other" ? "foreign" : attemptCid, original,policy,content:{
  #|             cid:await digest(bytes),sizeBytes:bytes.length,truncated:false,
  #|             expiresAt: mode==="expired"?"2001-01-01T00:00:00.000Z":"2099-01-01T00:00:00.000Z"}};
  #|         references[part] = {...body,evidenceRefCid:await digest(Buffer.from(canonical(body)))};
  #|       }
  #|       if(mode==="missing")delete references.validation;
  #|       if(mode==="changed")references.typedOutput.content.sizeBytes++;
  #|       if(mode==="accessor")Object.defineProperty(references,"typedInput",{get(){throw Error("unexpected read")}});
  #|       if(mode==="proxy")references.renderedInput = new Proxy(references.renderedInput,{getOwnPropertyDescriptor(){throw Error("unexpected trap")}});
  #|       return {status:"complete",references};
  #|     }}}}};
  #| }

///|
async test "full evidence admits only five current references from the exact handoff" {
  for
    mode in [
      "ok", "other", "expired", "changed", "missing", "accessor", "proxy",
    ] {
    let evaluation = client_admit_installed_local_options(
      evaluation_full_fixture(mode),
    ).unwrap().evaluation.unwrap()
    let binding : Json = {
      "subject": { "runDefinitionCid": "run", "authorityScopeCid": "scope" },
      "attemptCid": "attempt",
      "original": {
        "captureBundleCid": "bundle",
        "modelCallSlotCid": "slot",
        "semanticRequestCid": "request",
        "modelTaskCid": "task",
      },
      "policy": { "kind": "data_policy", "cid": "policy", "wire": "{}" },
      "wires": {
        "typedInput": "入力",
        "typedOutput": "output",
        "renderedInput": "文面",
        "contextManifest": "context",
        "validation": "validation",
      },
    }
    let received = Ref(None)
    let result = evaluation.capture_item(binding, () => true, refs => {
      received.val = Some(refs)
    })
    if mode == "ok" {
      assert_true(result is CaptureComplete)
      assert_true(
        received.val is Some((Object(parts), _)) && parts.length() == 5,
      )
    } else {
      assert_true(result is CaptureIncomplete)
      assert_true(received.val is None)
    }
  }
}

///|
test "original full Evidence permission is confined to the current full kind" {
  let reads = Ref(0)
  let original = () => {
    reads.val += 1
    (4096, Some(@model.Complete))
  }
  assert_eq(
    installed_evaluation_capture_policy("full", 8192, original),
    (4096, Some(@model.Complete)),
  )
  for kind in ["typed-input", "usage"] {
    assert_eq(
      installed_evaluation_capture_policy(kind, 8192, original),
      (8192, None),
    )
  }
  assert_eq(reads.val, 1)
}

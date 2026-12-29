///|
// Actual Local Run/checked preparation and original materials, pure ports only.
// No physical Store, grant, durable admission or execution is claimed here.
test "Local task material restores the exact captured wire and refuses a foreign Run" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let plan = fixture.preflight.intent.plan
  let wire = export_local_run_materials(
    plan,
    environment(),
    environment_wire,
    None,
  ).unwrap()
  let key = @host.client_request_scope_cid(plan.request)
  let original = @host.capture_client_task_materials_original(
    plan,
    key,
    wire,
    () => {
      @host.issue_client_run_policy_originals(
        plan.prepared,
        compiled=plan.compiled,
      ).map_err(_ => "policy")
    },
    _ => "encoding",
  ).unwrap()
  assert_true(
    physical_equal(@host.client_task_materials_original_plan(original), plan),
  )
  let cid = @host.client_task_materials_original_cid(original)
  let chunks = @host.client_task_materials_original_chunks(original)
  let reads = Ref(0)
  let restored = @host.read_client_task_material_with_original(
    key,
    cid,
    (_, name) => {
      reads.val += 1
      for (chunk_key, body) in chunks {
        if chunk_key == name {
          return Ok(
            Some({ key: name, revision: 0L, body: @utf8.encode(body), }),
          )
        }
      }
      Ok(None)
    },
    "custody",
    Some(original),
  ).unwrap()
  assert_eq(restored, wire)
  assert_eq(reads.val, 4)
  assert_eq(cid, @host.client_task_material_original_cid(wire).unwrap())
  assert_true(
    restore_local_run_materials(wire, "sha256:" + "f".repeat(64)) is Err(_),
  )
}

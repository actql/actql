///|
fn five_stage_manifest_fixture() -> (String, String, String) {
  let body =
    #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"host_policy_profile":{"capacity":{"max_aggregate_array_items":1,"max_artifact_bytes":1,"max_artifact_rows":1,"max_effect_items":1,"max_graph_input_edges":1,"max_graph_input_nodes":1,"max_graph_output_rows":1,"max_graph_paths":1,"max_infer_items":1,"max_model_input_tokens_per_item":1,"max_model_request_bytes_per_item":1,"max_model_total_duration_ms":1,"max_nested_value_bytes":1,"max_nested_value_depth":1,"max_temporal_matches_per_key":1,"max_temporal_output_rows":1,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
  let cid = "sha256:" + @sha.hex(@utf8.encode(body))
  let wire = body.replace(
    old="\"host_policy_profile\":",
    new="\"evidence_bundle_cid\":\"" + cid + "\",\"host_policy_profile\":",
  )
  let stage =
    #|{"id":"stage","inputs":{},"steps":[{"as":"rows","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]}}],"results":{"rows":{"from":"rows","fields":["id"]}}}
  let stages = ["first", "second", "third", "joined", "last"].map(id => {
    stage.replace(old="\"stage\"", new="\"" + id + "\"")
  })
  let prefix =
    #|{"version":"actql/0.1","id":"manifest","stages":[
  let suffix =
    #|],"results":{"out":{"from":{"stage":"last","result":"rows"}}}}
  (prefix + stages.join(",") + suffix, wire, cid)
}

///|
test "five-stage task manifest reports the missing JOIN ceiling as a typed failure" {
  let (program, wire, cid) = five_stage_manifest_fixture()
  try application_task_manifest_snapshot(program, wire, cid, "{}", None) catch {
    MissingJoinOutputCeiling(stage) => assert_eq(stage, "joined")
    error => raise error
  } noraise {
    _ => fail("task manifest accepted a JOIN without the required witness")
  }
}

///|
test "task manifest reports an Environment CID mismatch as a typed failure" {
  let (program, wire, _) = five_stage_manifest_fixture()
  let wrong_cid = "sha256:" + "0".repeat(64)
  try
    application_task_manifest_snapshot(program, wire, wrong_cid, "{}", None)
  catch {
    Environment(@environment.IdentityMismatch) => ()
    error => raise error
  } noraise {
    _ => fail("task manifest admitted a different Environment CID")
  }
}

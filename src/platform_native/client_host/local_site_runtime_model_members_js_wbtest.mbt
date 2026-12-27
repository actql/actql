///|
#cfg(target="js")
extern "js" fn site_runtime_model_member_fixture(
  authored : String,
  variant : String,
) -> String =
  #|(authored, variant) => {
  #|  const crypto = process.getBuiltinModule("node:crypto");
  #|  const encode = value => value === null || typeof value !== "object" ? JSON.stringify(value)
  #|    : Array.isArray(value) ? "[" + value.map(encode).join(",") + "]"
  #|    : "{" + Object.keys(value).sort().map(key => JSON.stringify(key) + ":" + encode(value[key])).join(",") + "}";
  #|  const cid = value => "sha256:" + crypto.createHash("sha256").update(encode(value)).digest("hex");
  #|  const schema = {additional_properties: false, fields: {text: {nullable: true, type: "string"}}, nullable: false, type: "object"};
  #|  const original = {authored_model_selector: "fixture-risk-model", connector_id: "models/fixture",
  #|    data_handling: {accepted_classifications: ["public", "internal"], allowed_regions: ["fixture-region"],
  #|      contract_cid: "sha256:" + "a".repeat(64), retention: "none", training_use: "forbidden"},
  #|    generation_config: {max_output_tokens: 32, seed_requested: -7, temperature: 0, top_p: 1},
  #|    input_contract: schema, input_schema_cid: cid(schema), max_items: 2,
  #|    output_contract: schema, output_schema_cid: cid(schema), prompt_template_cid: "sha256:" + "a".repeat(64),
  #|    retrieval_policy: "none", schema: "actql.model_task/0.1", streaming: false,
  #|    task_kind: "structured_generate", tool_policy: "none", version: "1"};
  #|  const oversized = variant === "oversized";
  #|  const tasks = Array.from({length: oversized ? 1 : 192}, (_, index) => {
  #|    const body = {...original, task_id: "model-task:risk-score-" + index + ".v1"};
  #|    if (variant === "foreign" && index === 191) body.connector_id = "models/foreign";
  #|    if (oversized) body.authored_model_selector = "m".repeat(66000);
  #|    return {...body, contract_cid: cid(body)};
  #|  }).sort((left, right) => cid(left).localeCompare(cid(right)));
  #|  const {evidence_bundle_cid, ...environment} = JSON.parse(authored);
  #|  environment.model_task_contracts = tasks;
  #|  return encode({...environment, evidence_bundle_cid: cid(environment)});
  #|}

///|
#cfg(target="js")
fn site_runtime_model_member_wire(
  authored : String,
) -> @environment.WireEnvironment raise {
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Expected the original Model Environment CID")
  }
  @host.admit_client_check_environment_wire(authored, cid).unwrap()
}

///|
#cfg(target="js")
test "HTTPS Site Runtime reads each selected Model contract within its own original bounds" {
  let connector = "site_fixture"
  let name = "environment.json"
  let runtime_wire =
    #|{"platform":"workerd"}
  let assets = @host.client_local_product_assets()
  let base = large_catalog_environment_wire(
    assets.environment,
    runtime_catalog_fixture_declaration(connector, 1),
    false,
    false,
  )
  let foreign = site_runtime_model_member_wire(
    site_runtime_model_member_fixture(base, "foreign"),
  )
  let runtime = local_runtime_empty(None)
  runtime.linked_manifest = Some(
    (runtime_wire, @sha.hex(@utf8.encode(runtime_wire))),
  )
  local_runtime_finish_open(
    runtime,
    local_runtime_install_assets(runtime, assets, None),
  ).unwrap()
  |> ignore
  defer runtime.close().unwrap()

  for variant in ["selected", "foreign", "oversized"] {
    let authored = site_runtime_model_member_fixture(base, variant)
    let body = @utf8.encode(authored)
    let wire = site_runtime_model_member_wire(authored)
    let mut total_bytes = 0
    let mut total_nodes = 0
    for index in 0..<@environment.member_count(wire, ModelTaskContracts) {
      let entry = @environment.member_at(wire, ModelTaskContracts, index).unwrap()
      let (bytes, nodes) = @environment.member_usage(entry)
      assert_eq(bytes <= 65536 && nodes <= 8192, variant != "oversized")
      total_bytes += bytes
      total_nodes += nodes
    }
    assert_true(total_bytes > 65536)
    if variant != "oversized" {
      assert_true(total_nodes > 8192)
      assert_eq(
        @environment.check_model_tasks(wire, {
          bodies: {
            max_bytes: 1048576,
            max_nodes: 65536,
            max_depth: 64,
            max_members: 256,
          },
          contracts: {
            max_nodes: 65536,
            max_depth: 64,
            max_text_bytes: 1048576,
          },
          max_work: 10000000,
        })
        .map(_ => ())
        .map_err(issue => issue.kind),
        Ok(()),
      )
    }
    let (path, sources, generation) = site_runtime_operator_fixture(
      authored, connector, runtime_wire,
    )
    for warm in [true, false] {
      with_funded_adoption_settings(
        path,
        sources,
        warm,
        (journal, issue) => {
          check_funded_adoption_settings_read(journal, issue, [(name, body)])
          let reads = if warm && variant == "selected" {
            [(Some(wire), true), (Some(foreign), false)]
          } else {
            [(if warm { Some(wire) } else { None }, variant == "selected")]
          }
          for (checked_wire, accepted) in reads {
            let result = journal
              .with_original_read(_ => {
                journal.with_runtime_binding_access((host, access, operations) => {
                  let host = {
                    ..host,
                    session: {
                      ..host.session,
                      settings: {
                        ..host.session.settings,
                        model_providers: Some(["models/fixture"]),
                      },
                    },
                  }
                  let result = host.bind_packaged_runtime_with_access(
                    runtime,
                    "operator",
                    "fixture",
                    name,
                    "run.json",
                    "runtime.json",
                    access,
                    operations~,
                    checked_wire~,
                  )
                  match (result, accepted) {
                    (Ok(_), true) => {
                      let file = host.packaged_runtime.unwrap().files[0]
                      Ok(
                        file.name == name &&
                        file.generation == generation &&
                        file.content_cid == "sha256:" + @sha.hex(body),
                      )
                    }
                    (Err(RuntimeBinding(EnvironmentMismatch)), false) =>
                      Ok(host.packaged_runtime is None)
                    (Err(issue), _) => Err(issue)
                    _ => Ok(false)
                  }
                })
              })
              .unwrap()
            guard result is Ok(true) else {
              fail(
                "Unexpected Model Runtime outcome for \{variant}, warm=\{warm}, accepted=\{accepted}",
              )
            }
          }
        },
        additional_names=["run.json", "runtime.json"],
      )
    }
  }
}

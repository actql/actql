///|
#cfg(target="js")
fn site_runtime_operator_fixture(
  authored : String,
  connector : String,
  runtime_wire : String,
) -> (String, NativeLocalInstalledSources, @filesystem.NativeFileGeneration) raise {
  let (path, _, _) = funded_adoption_settings_fixture(environment_bytes=2)
  let root = open_private_host_test_root(path~)
  defer root.close().unwrap()
  let profile : Json = { "connectorId": Json::string(connector) }
  let inventory : Json = {
    "version": "actql-config/0.1",
    "native": {
      "source": {
        "kind": "https_site",
        "sites": [
          {
            "site_file": "site.json",
            "profile_wire": Json::string(profile.stringify()),
          },
        ],
      },
    },
  }
  let inventory = @utf8.encode(inventory.stringify())
  for
    (file, body) in [
      ("environment.json", @utf8.encode(authored)),
      ("source-installation.json", inventory),
    ] {
    let previous = root.inspect_file_generation(file).unwrap().unwrap()
    root.reclaim_file_generation(file, previous).unwrap()
    ignore(local_adoption_write(root, file, body).unwrap())
  }
  let generation = root
    .inspect_file_generation("environment.json")
    .unwrap()
    .unwrap()
  let run = runtime_binding_test_originals()
    .iter()
    .find_first(pair => pair.0 == "run.json")
    .unwrap().1
  ignore(local_adoption_write(root, "run.json", run).unwrap())
  ignore(
    local_adoption_write(root, "runtime.json", @utf8.encode(runtime_wire)).unwrap(),
  )
  let source = admit_native_local_source_original(
    "source-installation.json",
    inventory,
    funding=(_, _) => true,
  )
  (path, { originals: [source], row_read_bindings: None, }, generation)
}

///|
#cfg(target="js")
test "Site Runtime binding uses original members with registered Models and a selected capacity" {
  let connector = "wide_fixture"
  let assets = @host.client_local_product_assets()
  let runtime_wire =
    #|{"platform":"workerd"}
  for
    (columns, has_model, dense_member) in [
      (480, false, false),
      (480, true, false),
      (1, false, true),
    ] {
    let authored = large_catalog_environment_wire(
      assets.environment,
      runtime_catalog_fixture_declaration(connector, columns),
      has_model,
      dense_member,
    )
    guard @json.parse(authored) is Object(fields) &&
      fields.get("evidence_bundle_cid") is Some(String(cid)) &&
      fields.get("host_policy_profile") is Some(Object(policy)) else {
      fail("Expected original Site settings")
    }
    let capacity = policy.get("capacity").unwrap()
    guard capacity is Object(components) else {
      fail("Expected original capacity fields")
    }
    let changed = components.copy()
    changed["max_relation_output_rows"] = Json::number(100000)
    let other_capacity = Json::object(changed)
    assert_true(capacity != other_capacity)
    let wire = @host.admit_client_check_environment_wire(authored, cid).unwrap()
    let (bytes, nodes, _) = @environment.emission_geometry(wire)
    if dense_member {
      assert_true(bytes <= local_runtime_environment_max_bytes)
      assert_true(nodes > local_runtime_environment_max_nodes)
    } else {
      assert_true(bytes > local_runtime_environment_max_bytes)
    }
    let files = [("environment.json", @utf8.encode(authored))]
    let (path, sources, generation) = site_runtime_operator_fixture(
      authored, connector, runtime_wire,
    )
    for fresh in [true, false] {
      with_funded_adoption_settings(
        path,
        sources,
        fresh,
        (journal, issue) => {
          check_funded_adoption_settings_read(journal, issue, files)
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
          let selected_model = if has_model {
            Some(["models/fixture"])
          } else {
            None
          }
          let cases = [
            (selected_model, None, "match"),
            (selected_model, Some(capacity), "match"),
            (selected_model, Some(other_capacity), "capacity"),
          ]
          if has_model {
            cases.push((Some(["models/foreign"]), None, "provider"))
          }
          for (providers, requested, expected) in cases {
            let result = journal
              .with_original_read(_ => {
                journal.with_runtime_binding_access((host, access, operations) => {
                  let host = {
                    ..host,
                    session: {
                      ..host.session,
                      settings: {
                        ..host.session.settings,
                        model_providers: providers,
                      },
                    },
                  }
                  let bound = host.bind_packaged_runtime_with_access(
                    runtime,
                    "operator",
                    "fixture",
                    "environment.json",
                    "run.json",
                    "runtime.json",
                    access,
                    operations~,
                    capacity_policy=requested,
                    checked_wire=if fresh { Some(wire) } else { None },
                  )
                  match (expected, bound) {
                    ("match", Ok(_)) => {
                      let binding = host.packaged_runtime.unwrap()
                      let selected = binding.files[0]
                      Ok(
                        selected.name == "environment.json" &&
                        selected.generation == generation &&
                        selected.content_cid == "sha256:" + @sha.hex(files[0].1) &&
                        binding.files.any(file => {
                          file.name == "source-installation.json"
                        }),
                      )
                    }
                    ("capacity", Err(RuntimeBinding(CapacityPolicyMismatch)))
                    | ("provider", Err(RuntimeBinding(EnvironmentMismatch))) =>
                      Ok(host.packaged_runtime is None)
                    (_, Err(issue)) => Err(issue)
                    _ => Ok(false)
                  }
                })
              })
              .unwrap()
            guard result is Ok(true) else {
              let issue = match result {
                Err(Journal(RuntimeBinding(EnvironmentMismatch))) =>
                  "environment mismatch"
                Err(Journal(RuntimeBinding(SourceOriginalChanged))) =>
                  "source changed"
                Err(Journal(RuntimeBinding(InstalledAssetsMismatch))) =>
                  "installed assets mismatch"
                Err(Journal(RuntimeBinding(CapacityPolicyMismatch))) =>
                  "capacity mismatch"
                Err(Journal(CapacityExceeded)) => "capacity reservation"
                Err(Journal(AuthorizationDenied)) => "binding authorization"
                Err(Journal(CustodyLost)) => "binding custody"
                Err(OriginalResourceScopePending) => "original Read scope"
                Err(CustodyLost) => "adoption custody"
                Err(_) => "other refusal"
                Ok(false) => "wrong selected original"
                Ok(true) => ""
              }
              fail(
                "Site Runtime columns=\{columns} model=\{has_model} warm=\{fresh} expected=\{expected}: \{issue}",
              )
            }
          }
        },
        additional_names=["run.json", "runtime.json"],
      )
    }
  }
}

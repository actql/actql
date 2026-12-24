///|
let host_signer_read_limits : ClientHostSignerReadLimits = {
  max_wire_bytes: 8192,
  max_nodes: 128,
  max_depth: 8,
  max_signers: 2,
}

///|
let host_signer_original : String =
  #|{"version":"actql-host/0.1","account_config":"./accounts.json","effect_policy":{"decision":"review"},"signers":{"ops-approver":{"principal":"ops","key_id":"ops-2026","private_key":"./keys/ops.pem","public_key":"./keys/ops.pub.pem","checkpoint_kinds":["effect_set"]}}}

///|
test "Host signers preserve the explicit original without issuing key authority" {
  let config = admit_client_host_signer_configuration(
    host_signer_original, host_signer_read_limits,
  ).unwrap()
  assert_eq(config.original_wire(), host_signer_original)
  assert_true(config.has_explicit_signers())
  assert_eq(config.signer_count(), 1)
  let signer = config.select_signer("ops-approver").unwrap()
  assert_eq(signer.name(), "ops-approver")
  assert_eq(signer.principal(), "ops")
  assert_eq(signer.key_id(), "ops-2026")
  assert_eq(signer.private_key_file(), "./keys/ops.pem")
  assert_eq(signer.public_key_file(), "./keys/ops.pub.pem")
  assert_true(signer.allows_kind(@checkpoint.EffectSet))
  assert_false(signer.allows_kind(@checkpoint.RunScope))
  assert_true(signer.allows_kind_name("effect_set"))
  assert_false(signer.allows_kind_name("run_scope"))
  assert_false(signer.allows_kind_name("EffectSet"))
  assert_false(signer.allows_kind_name("foreign"))
  assert_true(config.select_signer("OPS-APPROVER") is None)
  assert_true(config.signer_at(-1) is None)
  assert_true(config.signer_at(1) is None)
}

///|
test "missing and empty Host signers remain distinct without a fabricated default" {
  let missing = admit_client_host_signer_configuration(
    "{\"version\":\"actql-host/0.1\"}", host_signer_read_limits,
  ).unwrap()
  let empty = admit_client_host_signer_configuration(
    "{\"version\":\"actql-host/0.1\",\"signers\":{}}", host_signer_read_limits,
  ).unwrap()
  assert_false(missing.has_explicit_signers())
  assert_true(empty.has_explicit_signers())
  assert_eq(missing.signer_count(), 0)
  assert_eq(empty.signer_count(), 0)
  assert_true(missing.select_signer("local") is None)
  assert_true(empty.select_signer("local") is None)
}

///|
test "Host signers reject project and foreign roles rather than relabeling originals" {
  for
    wire in [
      host_signer_original.replace_all(
        old="actql-host/0.1",
        new="actql-config/0.1",
      ),
      host_signer_original.replace_all(
        old="\"account_config\"",
        new="\"model_tasks\"",
      ),
      host_signer_original.replace_all(
        old="\"public_key\"",
        new="\"publicKey\"",
      ),
      host_signer_original.replace_all(old="\"effect_set\"", new="\"foreign\""),
      host_signer_original.replace_all(old="[\"effect_set\"]", new="[]"),
      host_signer_original.replace_all(
        old="[\"effect_set\"]",
        new="[\"effect_set\",\"effect_set\"]",
      ),
    ] {
    assert_true(
      admit_client_host_signer_configuration(wire, host_signer_read_limits)
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

///|
test "Host signers reject missing null and wrong typed fields with no fallback" {
  for value in ["null", "false", "42", "[]", "\"\""] {
    assert_true(
      admit_client_host_signer_configuration(
        "{\"version\":\"actql-host/0.1\",\"signers\":" + value + "}",
        host_signer_read_limits,
      )
      is Err(InvalidHostSignerConfiguration),
    )
  }
  for
    field in [
      "principal", "key_id", "private_key", "public_key", "checkpoint_kinds",
    ] {
    // Every individual original field is required, including both key paths.
    let field_name = "\"" + field + "\""
    assert_true(
      admit_client_host_signer_configuration(
        host_signer_original.replace_all(old=field_name, new="\"missing\""),
        host_signer_read_limits,
      )
      is Err(InvalidHostSignerConfiguration),
    )
  }
  for value in ["null", "false", "42", "[]", "{}", "\"\"", "\"a\\u0000b\""] {
    assert_true(
      admit_client_host_signer_configuration(
        host_signer_original.replace_all(old="\"ops\"", new=value),
        host_signer_read_limits,
      )
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

///|
test "Site selection leaves a Calendar-only Host to its selected policy" {
  let calendar_fields =
    #|{"version":"actql-host/0.1","calendar":{"max_bytes":1000,"max_nodes":100,"max_depth":8,"max_zones":1,"max_transitions":0,"max_selection_work":10000}
  let calendar = calendar_fields + "}"
  assert_true(
    admit_client_site_host_configuration(
      calendar,
      host_signer_read_limits,
      calendar_selected=true,
    )
    is Ok(None),
  )
  assert_true(
    admit_client_site_host_configuration(
      calendar,
      host_signer_read_limits,
      calendar_selected=false,
    )
    is Err(InvalidHostSignerConfiguration),
  )
  for selection in ["\"signers\":null", "\"unrecognized\":false"] {
    let mixed = calendar_fields + "," + selection + "}"
    assert_true(
      admit_client_site_host_configuration(
        mixed,
        host_signer_read_limits,
        calendar_selected=true,
      )
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

///|
test "Host signer projection keeps duplicate Unicode and JSON rejection" {
  for
    wire in [
      "{}",
      "null",
      "[]",
      host_signer_original + "{}",
      host_signer_original.replace_all(
        old="\"principal\":\"ops\"",
        new="\"principal\":\"ops\",\"principal\":\"other\"",
      ),
      host_signer_original.replace_all(
        old="\"principal\":\"ops\"",
        new="\"principal\":\"ops\",\"princi\\u0070al\":\"other\"",
      ),
      host_signer_original.replace_all(old="\"ops\"", new="\"\\ud800\""),
    ] {
    assert_true(
      admit_client_host_signer_configuration(wire, host_signer_read_limits)
      is Err(InvalidHostSignerConfiguration),
    )
  }
  let preserved = host_signer_original.replace_all(
    old="./keys/ops.pem",
    new="../鍵/é\r\n.pem",
  )
  // Literal line breaks are not valid JSON; they are never normalized away.
  assert_true(
    admit_client_host_signer_configuration(preserved, host_signer_read_limits)
    is Err(InvalidHostSignerConfiguration),
  )
  let wire = host_signer_original.replace_all(
    old="./keys/ops.pem",
    new="../鍵/é\\r\\n.pem",
  )
  let config = admit_client_host_signer_configuration(
    wire, host_signer_read_limits,
  ).unwrap()
  assert_eq(
    config.select_signer("ops-approver").unwrap().private_key_file(),
    "../鍵/é\r\n.pem",
  )
  assert_eq(config.original_wire(), wire)
}

///|
test "Host signer projection enforces explicit byte and cardinality ceilings" {
  let exact : ClientHostSignerReadLimits = {
    ..host_signer_read_limits,
    max_wire_bytes: @utf8.encode(host_signer_original).length(),
    max_signers: 1,
  }
  assert_true(
    admit_client_host_signer_configuration(host_signer_original, exact) is Ok(_),
  )
  assert_true(
    admit_client_host_signer_configuration(host_signer_original + " ", exact)
    is Err(HostSignerConfigurationLimit),
  )
  let two = host_signer_original.replace_all(
    old="\"ops-approver\":",
    new="\"other\":{\"principal\":\"other\",\"key_id\":\"other\",\"private_key\":\"private.pem\",\"public_key\":\"public.pem\",\"checkpoint_kinds\":[\"run_scope\"]},\"ops-approver\":",
  )
  assert_true(
    admit_client_host_signer_configuration(two, {
      ..host_signer_read_limits,
      max_signers: 1,
    })
    is Err(HostSignerConfigurationLimit),
  )
  let pair = admit_client_host_signer_configuration(
    two, host_signer_read_limits,
  ).unwrap()
  assert_eq(pair.signer_count(), 2)
  assert_eq(pair.signer_at(0).unwrap().name(), "other")
  assert_eq(pair.signer_at(1).unwrap().name(), "ops-approver")
  for
    limits in [
      { ..host_signer_read_limits, max_wire_bytes: 0, },
      { ..host_signer_read_limits, max_nodes: 0, },
      { ..host_signer_read_limits, max_depth: 0, },
      { ..host_signer_read_limits, max_signers: 0, },
    ] {
    assert_true(
      admit_client_host_signer_configuration(host_signer_original, limits)
      is Err(HostSignerConfigurationLimit),
    )
  }
}

///|
test "Host configuration references the exact adopted execution Site originals" {
  let wire =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"runtime-key","target_triple":"aarch64-apple-darwin"}}
  let original = admit_client_host_signer_configuration(
    wire, host_signer_read_limits,
  ).unwrap()
  let selected = original.execution_site_files().unwrap()
  assert_eq(selected.site_binding, "site.json")
  assert_eq(selected.bundle_manifest, "runtime.json")
  assert_eq(selected.bundle_signature, "runtime.sig")
  assert_eq(selected.bundle_trust, "trust.json")
  assert_eq(selected.signature_key_id, "runtime-key")
  assert_eq(selected.target_triple, "aarch64-apple-darwin")
  assert_false(original.has_explicit_signers())
  assert_false(original.selects_file_site_placement())
  for
    invalid in [
      wire.replace_all(old="\"bundle_trust\"", new="\"key\""),
      wire.replace_all(old="\"trust.json\"", new="null"),
      wire.replace_all(old="actql-host/0.1", new="actql-config/0.1"),
    ] {
    assert_true(
      admit_client_host_signer_configuration(invalid, host_signer_read_limits)
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

///|
test "File Site placement alone admits a sixteen-file configuration inventory" {
  assert_true(client_local_configuration_file_count_supported(11, true, 0, 0))
  assert_false(client_local_configuration_file_count_supported(12, true, 0, 0))
  assert_false(
    client_local_configuration_file_count_supported(
      16,
      false,
      0,
      0,
      file_site_placement=true,
    ),
  )
  assert_true(
    client_local_configuration_file_count_supported(
      16,
      true,
      0,
      0,
      file_site_placement=true,
    ),
  )
  assert_false(
    client_local_configuration_file_count_supported(
      17,
      true,
      0,
      0,
      file_site_placement=true,
    ),
  )
  assert_true(client_local_configuration_file_count_supported(15, true, 4, 1))
  assert_false(
    client_local_configuration_file_count_supported(
      17,
      true,
      6,
      1,
      file_site_placement=true,
    ),
  )
}

///|
test "File producer selection requires distinct configured execution, evidence and movement roles" {
  let digest = (part : String) => "sha256:" + part.repeat(64)
  let budget = @remote.prepare_remote_dispatch_budget(65536L, 131072L).unwrap()
  let budget_wire =
    #|{"retained_bytes":"65536","execution_bytes":"131072","budget_cid":"BUDGET"}
  let budget_wire = budget_wire.replace_all(
    old="BUDGET",
    new=@remote.remote_dispatch_budget_cid(budget),
  )
  let site =
    #|{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"aarch64-apple-darwin"}
  let producer =
    #|{"site":SITE,"coordinator_authority":"operator","operation_capability_cid":"OPERATION","evidence_issuer_capability_cid":"ISSUER","budget":BUDGET,"source_grant_cid":"SOURCE","destination_grant_cid":"DESTINATION","route_capability_cid":"ROUTE"}
  let producer = producer
    .replace_all(
      old="SITE",
      new=site.replace_all(old="site.json", new="producer.json"),
    )
    .replace_all(old="OPERATION", new=digest("1"))
    .replace_all(old="ISSUER", new=digest("2"))
    .replace_all(old="BUDGET", new=budget_wire)
    .replace_all(old="SOURCE", new=digest("4"))
    .replace_all(old="DESTINATION", new=digest("5"))
    .replace_all(old="ROUTE", new=digest("6"))
  let wire = "{\"version\":\"actql-host/0.1\",\"execution_site\":" +
    site.strip_suffix("}").unwrap().to_owned() +
    ",\"file_producer\":" +
    producer +
    "}}"
  let configuration = admit_client_host_signer_configuration(
    wire, host_signer_read_limits,
  ).unwrap()
  assert_false(configuration.selects_file_site_placement())
  let selected = configuration.file_producer_selection().unwrap()
  assert_eq(selected.source_grant_cid, digest("4"))
  assert_eq(selected.destination_grant_cid, digest("5"))
  assert_eq(selected.evidence_issuer_capability_cid, digest("2"))
  let store =
    #|,"runtime_store":{"root":"/var/actql/runtime","max_bytes":"131072","max_record_bytes":"65536","max_operations":2,"max_transfers":2}}
  let gateway =
    #|,"gateway":"gateway.json","receiver_registration":{"operation_capability_cid":"RECEIVE","issuer_capability_cid":"EVIDENCE","budget":BUDGET}}}
  let enabled = wire
    .strip_suffix("}}")
    .unwrap()
    .to_owned()
    .replace_all(
      old=producer,
      new=producer.strip_suffix("}").unwrap().to_owned() + store,
    ) +
    gateway
    .replace_all(old="RECEIVE", new=digest("7"))
    .replace_all(old="EVIDENCE", new=digest("8"))
    .replace_all(old="BUDGET", new=budget_wire)
  assert_true(
    admit_client_host_signer_configuration(enabled, host_signer_read_limits)
    .unwrap()
    .selects_file_site_placement(),
  )
  assert_false(
    admit_client_host_signer_configuration(
      enabled.replace_all(old="producer.json", new="site.json"),
      host_signer_read_limits,
    )
    .unwrap()
    .selects_file_site_placement(),
  )
  for
    wrong in [
      wire.replace_all(old=digest("4"), new=digest("1")),
      wire.replace_all(old=digest("4"), new=digest("5")),
      wire.replace_all(old=digest("2"), new=digest("4")),
      wire.replace_all(
        old="\"source_grant_cid\"",
        new="\"file_read_grant_cid\"",
      ),
    ] {
    assert_true(
      admit_client_host_signer_configuration(wrong, host_signer_read_limits)
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

///|
test "administrator gateway peers come from one adopted credential file" {
  let host =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"aarch64-apple-darwin","gateway":"gateway-tls.json"}}
  let selected = admit_client_host_signer_configuration(
    host, host_signer_read_limits,
  ).unwrap()
  assert_eq(selected.execution_site_gateway_file(), Some("gateway-tls.json"))
  let credentials =
    #|{"key":"fixture key","cert":"fixture cert","ca":"fixture CA","peers":[{"certificate":"fixture peer cert","site_binding":"site.json"}]}
  let material = selected
    .admit_execution_site_gateway_credentials(
      @utf8.encode(credentials),
      host_signer_read_limits,
    )
    .unwrap()
  assert_eq(material.key, "fixture key")
  assert_eq(material.cert, "fixture cert")
  assert_eq(material.ca, "fixture CA")
  assert_eq(material.peers.length(), 1)
  assert_eq(material.peers[0].certificate, "fixture peer cert")
  assert_true(material.peers[0].role is ExecutionSite)
  let anchor =
    #|{"certificate":"fixture peer cert","site_binding":"site.json"}
  let foreign =
    #|{"certificate":"fixture peer cert","site_binding":"foreign.json"}
  let ca =
    #|"ca":"fixture CA"
  let null_ca =
    #|"ca":null
  for
    invalid in [
      credentials.replace_all(old=anchor, new=foreign),
      credentials.replace_all(old=anchor, new=""),
      credentials.replace_all(old=ca, new=null_ca),
    ] {
    assert_true(
      selected.admit_execution_site_gateway_credentials(
        @utf8.encode(invalid),
        host_signer_read_limits,
      )
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

///|
test "receiver registration requires both existing Resident capability CIDs" {
  let host =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"aarch64-apple-darwin","receiver_registration":{"operation_capability_cid":"OPERATION","issuer_capability_cid":"ISSUER"}}}
  let operation = "sha256:" + "7".repeat(64)
  let issuer = "sha256:" + "8".repeat(64)
  let original = host
    .replace_all(old="OPERATION", new=operation)
    .replace_all(old="ISSUER", new=issuer)
  let selected = admit_client_host_signer_configuration(
      original, host_signer_read_limits,
    )
    .unwrap()
    .execution_site_receiver_registration()
    .unwrap()
  assert_eq(selected.operation_capability_cid, operation)
  assert_eq(selected.issuer_capability_cid, issuer)
  let budget = @remote.prepare_remote_dispatch_budget(65536L, 131072L).unwrap()
  let budget_cid = @remote.remote_dispatch_budget_cid(budget)
  let budget_wire =
    #|,"budget":{"retained_bytes":"65536","execution_bytes":"131072","budget_cid":"BUDGET"}}}}
  let installed = original.strip_suffix("}}}").unwrap().to_owned() +
    budget_wire.replace_all(old="BUDGET", new=budget_cid)
  let retained = admit_client_host_signer_configuration(
    installed, host_signer_read_limits,
  )
  .unwrap()
  .execution_site_receiver_registration()
  .unwrap().budget.unwrap()
  assert_eq(@remote.remote_dispatch_budget_cid(retained), budget_cid)
  assert_eq(
    @remote.remote_dispatch_budget_capacity(retained),
    (65536L, 131072L),
  )
  assert_true(
    admit_client_host_signer_configuration(
      installed.replace_all(old="65536", new="65535"),
      host_signer_read_limits,
    )
    is Err(InvalidHostSignerConfiguration),
  )

  for
    invalid in [
      original.replace_all(old=operation, new="not-a-cid"),
      original.replace_all(old=issuer, new="not-a-cid"),
      original.replace_all(
        old="issuer_capability_cid",
        new="destination_grant_cid",
      ),
    ] {
    assert_true(
      admit_client_host_signer_configuration(invalid, host_signer_read_limits)
      is Err(InvalidHostSignerConfiguration),
    )
  }
}

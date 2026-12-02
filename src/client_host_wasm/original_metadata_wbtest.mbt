///|
fn metadata_selection_projection_fixture(
  wire : String,
  first_write~ : Bool = false,
) -> (
  Bytes,
  (UInt64, UInt64)?,
  String?,
  StoredSDKSettingsCids?,
  @host.ClientLocalJournalSettingsOriginal?,
)? {
  let source = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 1048576,
    max_nodes: 16384,
    max_depth: 64,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 16384,
    max_depth: 64,
    max_string_bytes: 1048576,
    max_total_string_bytes: 1048576,
  }).unwrap()
  let object = @decode.closed_object(cursor, ["files", "managed_root"]).unwrap()
  original_configuration_selection_projection(object, first_write)
}

///|
fn metadata_selection_fixture(wire : String) -> Bytes? {
  metadata_selection_projection_fixture(wire).map(pair => pair.0)
}

///|
test "original metadata selection emits the existing empty and one-file preimages" {
  assert_eq(
    metadata_selection_fixture("{\"files\":[],\"managed_root\":null}"),
    Some(
      b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    ),
  )
  let body = metadata_selection_fixture(
    "{\"files\":[{\"name\":\"a.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"2\"}],\"managed_root\":null}",
  ).unwrap()
  assert_eq(
    body, b"{\"files\":[{\"content_cid\":\"sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a\",\"device\":\"1\",\"inode\":\"2\",\"name\":\"a.json\",\"size\":\"2\"}],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
  )
}

///|
test "original metadata selection refuses changed byte length and foreign fields" {
  for
    file in [
      "{\"name\":\"a.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"3\"}",
      "{\"name\":\"a.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"2\",\"foreign\":true}",
    ] {
    assert_true(
      metadata_selection_fixture(
        "{\"files\":[" + file + "],\"managed_root\":null}",
      )
      is None,
    )
  }
  assert_true(metadata_selection_fixture("{\"files\":[]}") is None)
}

///|
test "original metadata selection retains an observed managed root with exact file identity" {
  assert_eq(
    metadata_selection_fixture(
      "{\"files\":[{\"name\":\"a.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"2\"}],\"managed_root\":{\"device\":\"3\",\"inode\":\"4\",\"path\":\"/original/results\"}}",
    ),
    Some(
      b"{\"files\":[{\"content_cid\":\"sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a\",\"device\":\"1\",\"inode\":\"2\",\"name\":\"a.json\",\"size\":\"2\"}],\"managed_root\":{\"device\":\"3\",\"inode\":\"4\",\"path\":\"/original/results\"},\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    ),
  )
}

///|
test "original metadata selection covers eight files and a large original body" {
  let body = String::make(45173, 'x')
  let files = [
    "{\"name\":\"compute.json\",\"body\":\"" +
    body +
    "\",\"device\":\"16777234\",\"inode\":\"377981420\",\"size\":\"45173\"}",
  ]
  for
    name in [
      "environment.json", "result-policy.json", "retention-policy.json", "retention.json",
      "run-policy-profile.json", "sdk-read.json", "store.json",
    ] {
    files.push(
      "{\"name\":\"" +
      name +
      "\",\"body\":\"{}\",\"device\":\"16777234\",\"inode\":\"377981420\",\"size\":\"2\"}",
    )
  }
  let wire = "{\"files\":[" +
    files.join(",") +
    "],\"managed_root\":{\"device\":\"16777234\",\"inode\":\"377981423\",\"path\":\"/original/results\"}}"
  let result = metadata_selection_fixture(wire).unwrap()
  let (first_manifest, _, _, _, original) = metadata_selection_projection_fixture(
    wire,
    first_write=true,
  ).unwrap()
  assert_eq(first_manifest, result)
  let rows = original.unwrap().rows()
  assert_eq(rows.length(), 9)
  assert_eq(rows[1].target.key, "file:compute.json")
  assert_eq(rows[1].body, @utf8.encode(body))
  assert_true(metadata_selection_projection_fixture(wire).unwrap().4 is None)
  let source = @source.parse_json_bytes_preserving(result, {
    max_input_bytes: 8192,
    max_nodes: 128,
    max_depth: 4,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 128,
    max_depth: 4,
    max_string_bytes: 1024,
    max_total_string_bytes: 8192,
  }).unwrap()
  let object = @decode.closed_object(cursor, [
    "files", "managed_root", "version",
  ]).unwrap()
  let selected = @decode.elements(@decode.required(object, "files").unwrap()).unwrap()
  assert_eq(selected.length(), 8)
  let first = @decode.open_object(selected[0]).unwrap()
  assert_eq(required_text(first, "name"), Some("compute.json"))
  assert_eq(required_text(first, "size"), Some("45173"))
  assert_eq(
    required_text(first, "content_cid"),
    Some(
      "sha256:36d88b4624d19e9694b51c22be9475ccda469b2c9c1a98b608517540b53534b5",
    ),
  )
}

///|
test "original metadata selection requires lexical order and refuses duplicates" {
  let short = "{\"name\":\"z.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"2\"}"
  let long = "{\"name\":\"aa.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"2\"}"
  assert_true(
    metadata_selection_fixture(
      "{\"files\":[" + long + "," + short + "],\"managed_root\":null}",
    )
    is Some(_),
  )
  for files in [short + "," + long, long + "," + long] {
    assert_true(
      metadata_selection_fixture(
        "{\"files\":[" + files + "],\"managed_root\":null}",
      )
      is None,
    )
  }
}

///|
test "retained SDK selection holds the exact three original setting digests" {
  let (_, _, store, cids, _) = metadata_selection_projection_fixture(
    "{\"files\":[{\"name\":\"result-policy.json\",\"body\":\"{}\",\"device\":\"1\",\"inode\":\"2\",\"size\":\"2\"},{\"name\":\"run-policy-profile.json\",\"body\":\"[]\",\"device\":\"1\",\"inode\":\"3\",\"size\":\"2\"},{\"name\":\"sdk-read.json\",\"body\":\"null\",\"device\":\"1\",\"inode\":\"4\",\"size\":\"4\"},{\"name\":\"store.json\",\"body\":\"true\",\"device\":\"1\",\"inode\":\"5\",\"size\":\"4\"}],\"managed_root\":{\"device\":\"9\",\"inode\":\"10\",\"path\":\"/original/results\"}}",
  ).unwrap()
  assert_eq(
    cids.unwrap().read,
    "sha256:74234e98afe7498fb5daf1f36ac2d78acc339464f950703b8c019892f982b90b",
  )
  assert_eq(
    cids.unwrap().profile,
    "sha256:4f53cda18c2baa0c0354bb5f9a3ecbe5ed12ab4d8e11ba873c2f11161202b945",
  )
  assert_eq(
    cids.unwrap().policy,
    "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a",
  )
  assert_eq(
    store,
    Some(
      "sha256:b5bea41b6c623f7c09f1bf24dcae58ebab3c0cdd90ad966bc43a45b44867e12b",
    ),
  )
}

///|
fn retained_sdk_metadata_fixture(
  sdk_wire : String,
  caller : String,
  live_account : String?,
  settings : Int32,
) -> @decode.ObjectView raise {
  let writer = @encode.writer(65536, 16, 3)
  @encode.begin_object(writer)
  @encode.key(writer, "retained_sdk")
  @encode.begin_object(writer)
  @encode.key(writer, "read")
  @encode.string_value(writer, sdk_wire)
  @encode.key(writer, "observed_principal")
  @encode.string_value(writer, caller)
  @encode.key(writer, "settings")
  @encode.number_value(writer, settings.to_double())
  if live_account is Some(wire) {
    @encode.key(writer, "live_account")
    @encode.string_value(writer, wire)
  }
  @encode.end_object(writer)
  @encode.end_object(writer)
  let body = @utf8.encode(@encode.finish(writer))
  let source = @source.parse_json_bytes_preserving(body, {
    max_input_bytes: 65536,
    max_nodes: 16,
    max_depth: 3,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 16,
    max_depth: 3,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap()
  @decode.closed_object(cursor, ["retained_sdk"]).unwrap()
}

///|
test "retained standard SDK admission requires the same live Account and actual caller" {
  let subjects : @authorization.LocalStandardAccountSubjects = {
    account_id: "local-ff286fb0-edf2-42b4-a656-f57898d21339",
    principal: "installed-owner",
    control_connection: "local-control",
    configured_connections: [],
    model_tasks: [],
    request_target: None,
    signing_key_resource: None,
  }
  let wire = @authorization.local_standard_account_configuration(subjects).unwrap()
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let bytes = @utf8.encode(wire)
  let root = "/private/retained-standard-fixture"
  let fresh = @host.client_local_product_sdk_bootstrap_with_standard_account(
    root,
    "2026-10-12T00:00:00.000Z",
    account,
    bytes,
    subjects.principal,
    subjects.control_connection,
  ).unwrap()
  let read_wire = @publication.local_sdk_result_read_selection_wire(fresh.read)
  let read_cid = @publication.local_sdk_result_read_selection_cid(fresh.read)
  let settings_original = b"retained settings manifest"
  let settings_cid = "sha256:" + @sha.hex(settings_original)
  let physical : @host.ClientLocalInitializationPhysical = {
    nonce: "0".repeat(64),
    parent: (1UL, 2UL),
    root: (1UL, 3UL),
    source_root: (1UL, 4UL),
    source_file: "account.json",
    source_path: root + "/source",
    source_generation: (1UL, 5UL, bytes.length().to_int64()),
    state_name: @host.client_local_journal_state_directory(),
  }
  let body = @host.client_local_initialization_body(
    account, bytes, settings_original, physical,
  ).unwrap()
  let original = @host.select_client_local_journal_installation(
    account, bytes, settings_original, physical, body,
  ).unwrap()
  let retained : StoredInitializationOriginal = {
    original,
    settings_cid,
    account_cid: "sha256:" + @sha.hex(bytes),
    intent_cid: "sha256:" + @sha.hex(body),
    standard_sdk_control: None,
  }
  let nonce = 16851L
  assert_eq(
    open(
      nonce, 1048576L, 8, 1048576, 10000, 40, 40, 33554432L, 67108864L, 67108864L,
      0L,
    ),
    0,
  )
  let instance = selected(nonce).unwrap()
  let slot = @buffers.reserve_output_buffer(instance.pool, 1024, 0L, () => true).unwrap()
  let settings_handle = 595
  instance.original_metadata[settings_handle] = {
    input: 0,
    kind: 4,
    slot,
    borrow: Err(Closed),
    invoked: true,
    produced: true,
    output_closed: false,
    project: None,
    journal_metadata_workspace: None,
    first_write_capacity: 0,
    first_settings: None,
    first_settings_workspace: None,
    installation: None,
    managed_root: None,
    managed_settings_cid: Some(settings_cid),
    managed_store_authority_cid: None,
    sdk_settings_cids: Some({
      read: read_cid,
      profile: @host.client_local_run_policy_profile_cid(fresh.profile),
      policy: @publication.local_sdk_result_read_selection_data_policy_cid(
        fresh.read,
      ),
    }),
  }
  let admitted = original_standard_sdk_control(
      instance,
      retained_sdk_metadata_fixture(
        read_wire,
        subjects.principal,
        Some(wire),
        settings_handle,
      ),
      retained,
      account,
    )
    .unwrap()
    .unwrap()
  assert_eq(admitted.principal, subjects.principal)
  assert_eq(admitted.connection, subjects.control_connection)
  assert_eq(admitted.read_cid, read_cid)
  for
    packet in [
      retained_sdk_metadata_fixture(
        read_wire,
        "other-user",
        Some(wire),
        settings_handle,
      ),
      retained_sdk_metadata_fixture(
        read_wire,
        subjects.principal,
        None,
        settings_handle,
      ),
      retained_sdk_metadata_fixture(
        read_wire,
        subjects.principal,
        Some("{}"),
        settings_handle,
      ),
      retained_sdk_metadata_fixture(
        read_wire,
        subjects.principal,
        Some(wire),
        settings_handle + 1,
      ),
      retained_sdk_metadata_fixture(
        read_wire + " ",
        subjects.principal,
        Some(wire),
        settings_handle,
      ),
    ] {
    assert_true(
      original_standard_sdk_control(instance, packet, retained, account)
      is Err(-32),
    )
  }
  instance.original_metadata.remove(settings_handle) |> ignore
  assert_eq(close_pool(nonce), 0)
}

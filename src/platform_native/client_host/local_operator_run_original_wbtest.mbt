///|
test "operator Run registration keeps only the selected original and expires with the Session" {
  let (path, root_opening, custody) = product_staging_test_roots(
    name="adopted-run-original",
  )
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  let files = runtime_binding_test_originals()
  let selected = name => {
    files.iter().find_first(pair => pair.0 == name).unwrap().1
  }
  let reviewer_file = "reviewer.json"
  let reviewer_body = @utf8.encode(local_reviewer_selection_wire)
  let body = @utf8.encode(
    @utf8.decode(selected("config.json"))
    .replace(
      old="\"run_file\":\"run.json\"",
      new="\"reviewer_file\":\"reviewer.json\",\"run_file\":\"run.json\"",
    )
    .replace(
      old="\"installation_files\":[",
      new="\"installation_files\":[\"reviewer.json\",",
    ),
  )
  let settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, @utf8.decode(body)),
  )
  local_adoption_write(root, "config.json", body).unwrap() |> ignore
  local_adoption_write(root, reviewer_file, reviewer_body).unwrap() |> ignore
  for name in ["run.json", "account.json"] {
    local_adoption_write(root, name, selected(name)).unwrap() |> ignore
  }
  let crypto = epoch_test_crypto()
  defer crypto.close_checked().unwrap()
  // The scoped Node fixture uses the Journal directory lock. The legacy
  // private root retains its Native adoption lock.
  let scoped = root_opening is CurrentOriginalReadRoots(_, _)
  let adoption = prepare_local_existing_adoption_capture(
    {
      parent_path: path,
      state_name: @host.client_local_journal_state_directory(),
      source_path: path,
      source_name: "account.json",
      account_id: settings.account_id,
      configuration_files: ["config.json", reviewer_file, "run.json"],
      managed_root_path: if scoped {
        Some(path + "/" + @host.client_local_publication_results_directory())
      } else {
        None
      },
    },
    crypto,
    root_opening,
    existing_only=false,
  ).unwrap()
  let reply = if scoped {
    adoption.open(
      canonical_journal=true,
      journal_open=Some(@local_journal.open_host_journal),
    )
  } else {
    adoption.open()
  }
  assert_true(reply.issue() is None)
  let session = adoption.original_session().unwrap()
  assert_true(session.retained_product is None)
  assert_true(session.effect_reviewer_file() is None)
  let run = selected("run.json")
  let retain = original => {
    session.retain_operator_configuration(
      "config.json", body, settings, "environment.json", "evidence", original,
    )
  }
  let admit = fn(
    name : String,
    bytes : Bytes,
  ) -> NativeLocalOperatorRunOriginal raise {
    NativeLocalOperatorRunOriginal::admit(name, bytes).unwrap()
  }
  assert_true(retain(None) is Err(CustodyLost))
  assert_true(retain(Some(admit("other.json", run))) is Err(CustodyLost))
  let changed = @utf8.encode(@utf8.decode(run) + " ")
  assert_true(retain(Some(admit("run.json", changed))) is Err(CustodyLost))
  assert_true(session.operator_run is None)
  let original = admit("run.json", run)
  retain(Some(original)).unwrap()
  assert_eq(session.effect_reviewer_file(), Some(reviewer_file))
  assert_eq(
    session.selected_configuration(reviewer_file).unwrap(),
    reviewer_body,
  )
  assert_true(
    physical_equal(
      session.operator_run.unwrap().installation,
      original.installation,
    ),
  )
  assert_true(retain(Some(original)) is Err(CustodyLost))
  assert_true(original.select("run.json", changed) is None)
  assert_true(adoption.close().issue() is None)
  assert_true(session.selected_configuration("run.json") is Err(Closed))
}

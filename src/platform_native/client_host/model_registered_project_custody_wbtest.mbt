///|
fn registered_project_files(
  source : @filesystem.Root,
) -> (Array[String], Bytes, @filesystem.NativeFileGeneration) {
  let project =
    #|{"version":"actql-config/0.1","model_tasks":"./model-tasks.json"}
  let registry =
    #|{"version":"actql-model-tasks/0.1","tasks":{"model-task:chosen":"./chosen.json"},"providers":{"fixture":{"type":"fixture"}},"default_provider":"fixture"}
  let task =
    #|{"task":"model-task:chosen","input":{},"output":{},"instructions":"original"}
  let policy =
    #|{"ca_path":"/fixture.pem","connect_timeout_ms":500,"operation_timeout_ms":1250,"credential_expires_at_ms":1798761600000,"max_projection_frames":100,"attempt_tokens":500,"attempt_cost_units":0,"input_classification":"internal","provider_region":"fixture","provider_retention":false,"provider_training_use":false,"retention_contract_file":"retention.json","metadata_retention_file":"metadata.json","clock_contract_file":"clock.json","data_policy_file":"data.json","available_until":"2027-01-01T00:00:00.000Z","delete_by":"2027-01-02T00:00:00.000Z","extension_ceiling_at":"2027-01-02T00:00:00.000Z","metadata_delete_by":"2027-01-03T00:00:00.000Z"}
  let names = ["chosen.json"]
  let body = @utf8.encode(task)
  let generation = local_adoption_write(source, "chosen.json", body).unwrap()
  // Only locator documents are interpreted during configuration selection.
  for
    (name, wire) in [
      ("actql.config.json", project),
      ("model-tasks.json", registry),
      ("policy.json", policy),
      ("profile.json", "{}"),
      ("execution.json", "{}"),
      ("retention.json", "{}"),
      ("metadata.json", "{}"),
      ("clock.json", "{}"),
      ("data.json", "{}"),
    ] {
    local_adoption_write(source, name, @utf8.encode(wire)).unwrap() |> ignore
    names.push(name)
  }
  (names, body, generation)
}

///|
fn registered_project_selection(
  source : @filesystem.Root,
  names : Array[String],
  task : String,
) -> Result[NativeLocalConfigurationSelection, NativeLocalAdoptionIssue] {
  select_native_local_configuration(
    source,
    "account.json",
    names,
    None,
    epoch_test_crypto(),
    model_configurations=Some([
      {
        provider_id: "fixture",
        files: RegisteredModelFiles("profile.json", task),
        execution: Some("execution.json"),
        policy: Some("policy.json"),
        limits: @host.client_local_model_task_limits().bodies,
        system_ca_supported: false,
      },
    ]),
    construction=Some(_ => true),
  )
}

///|
test "registered Project requires its selected Task and the same file generation even for equal bytes" {
  let (path, _, _) = product_staging_test_roots(name="project-task-generation")
  let source = open_private_host_test_root(path~)
  let (names, body, generation) = registered_project_files(source)
  let original = registered_project_selection(
    source, names, "model-task:chosen",
  ).unwrap()
  assert_true(
    registered_project_selection(source, names, "model-task:other")
    is Err(InvalidInput),
  )
  original.check_source(source).unwrap()
  // Stage the replacement while the original still owns its inode.
  let next = source.create_writer("next.stage", generation.size).unwrap()
  next.append(body).unwrap()
  source.reclaim_generation("chosen.json", generation).unwrap()
  let replacement = next.seal("chosen.json").unwrap()
  assert_true(replacement != generation)
  assert_eq(
    local_adoption_read(source, "chosen.json", generation.size).unwrap().0,
    body,
  )
  assert_true(original.check_source(source) is Err(SourceChanged))
  source.close().unwrap()
}

///|
#cfg(target="js")
fn check_registered_registry_return(lose_close_reply : Bool) -> Unit raise {
  let path = create_epoch_test_directory()
  let physical = @node_filesystem.node_local_filesystem()
  let descriptor = Ref(None)
  let opens = Ref(0)
  let closes = Ref(0)
  let offsets = []
  let primitives : @filesystem.LocalRootPrimitives = {
    ..physical,
    open_read: name => {
      (physical.open_read)(name).map(fd => {
        if name.has_suffix("/model-tasks.json") {
          descriptor.val = Some(fd)
          opens.val += 1
        }
        fd
      })
    },
    read_at: (fd, offset, limit) => {
      if descriptor.val != Some(fd) {
        return (physical.read_at)(fd, offset, limit)
      }
      offsets.push(offset)
      if offset == 0L {
        (physical.read_at)(fd, offset, Int32::min(7, limit))
      } else if lose_close_reply {
        (physical.read_at)(fd, offset, limit)
      } else {
        Err(@filesystem.Read("registry read interrupted"))
      }
    },
    close: fd => {
      if descriptor.val == Some(fd) {
        closes.val += 1
        if lose_close_reply {
          (physical.close)(fd).unwrap()
          return Err(@filesystem.Cleanup("registry close unconfirmed"))
        }
      }
      (physical.close)(fd)
    },
  }
  let source = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  let (names, _, _) = registered_project_files(source)
  let result = registered_project_selection(source, names, "model-task:chosen")
  if lose_close_reply {
    guard result
      is Err(
        ReadPending(reader, @filesystem.Cleanup("registry close unconfirmed")),
      ) else {
      fail(
        "the Project did not retain the original unconfirmed registry Reader",
      )
    }
    // A missing acknowledgement cannot authorize reuse of the descriptor number.
    assert_true(
      reader.close() is Err(@filesystem.Cleanup("registry close unconfirmed")),
    )
    assert_true(reader.next(1) is Err(@filesystem.ReaderClosed))
  } else {
    assert_true(
      result is Err(Filesystem(@filesystem.Read("registry read interrupted"))),
    )
    assert_eq(offsets, [0L, 7L])
  }
  assert_eq((opens.val, closes.val), (1, 1))
  assert_true((physical.descriptor_info)(descriptor.val.unwrap()) is Err(_))
  source.close().unwrap()
}

///|
#cfg(target="js")
test "registered Project returns the original registry descriptor after a partial read fails" {
  check_registered_registry_return(false)
}

///|
#cfg(target="js")
test "registered Project retains the same Reader when its registry close reply is lost" {
  check_registered_registry_return(true)
}

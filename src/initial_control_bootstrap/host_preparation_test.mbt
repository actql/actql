///|
test "selected startup validates the original before consuming the retained input" {
  let startup = @initial_control_bootstrap.create_node_startup()
  let checks = Ref(0)
  let observe = () => checks.val += 1
  assert_true(startup.admit_host_input())
  assert_false(startup.retain_host_input(1, () => panic()))
  assert_false(startup.retain_host_input(0, () => false))
  assert_true(startup.admit_host_input())
  assert_true(startup.retain_host_input(0, () => true))
  assert_false(startup.admit_host_input())
  assert_false(startup.retain_host_input(0, () => panic()))
  assert_false(startup.selected_host_current(() => panic()))
  assert_false(startup.prepare_selected_host(false, () => false, observe))
  assert_eq(checks.val, 1)
  assert_true(startup.prepare_selected_host(false, () => true, observe))
  assert_eq(checks.val, 2)
  assert_false(
    startup.prepare_selected_host(false, () => panic(), () => panic()),
  )
  assert_true(startup.selected_host_current(() => true))
  assert_false(startup.can_retire_selected_host(() => false))
  assert_true(startup.can_retire_selected_host(() => true))
  startup.retire_selected_host()
  assert_false(startup.selected_host_current(() => panic()))
  assert_false(startup.admit_host_input())
  assert_true(startup.can_retire_selected_host(() => true))
}

///|
test "selected startup observes an endpoint only for its Local input" {
  let selected = @initial_control_bootstrap.select_local_host_input
  assert_false(selected(_ => false, () => panic()))
  assert_false(selected(mode => mode == "local", () => true))
  assert_true(selected(mode => mode == "local", () => false))
}

///|
test "selected open validates an omitted input without a caller snapshot" {
  let startup = @initial_control_bootstrap.create_node_startup()
  assert_true(startup.prepare_selected_host(true, () => panic(), () => ()))
  assert_true(startup.selected_host_current(() => true))
}

///|
test "selected Local input rejects foreign keys and profiles before inspecting the directory" {
  let keys = ["mode", "installation", "profile"]
  assert_false(
    @initial_control_bootstrap.admit_selected_local_input(
      4,
      _ => panic(),
      (_, _) => panic(),
      () => panic(),
    ),
  )
  assert_false(
    @initial_control_bootstrap.admit_selected_local_input(
      3,
      name => keys.contains(name),
      (_, _) => false,
      () => panic(),
    ),
  )
  assert_true(
    @initial_control_bootstrap.admit_selected_local_input(
      3,
      name => keys.contains(name),
      (name, value) => {
        (name == "mode" && value == "local") ||
        (name == "profile" && value == "mock")
      },
      () => {
        @initial_control_bootstrap.admit_selected_local_installation(
          1,
          name => name == "directory",
          () => 4,
        )
      },
    ),
  )
  assert_false(
    @initial_control_bootstrap.admit_selected_local_installation(
      2,
      _ => panic(),
      () => panic(),
    ),
  )
  assert_false(
    @initial_control_bootstrap.admit_selected_local_installation(
      1,
      _ => false,
      () => panic(),
    ),
  )
  assert_false(
    @initial_control_bootstrap.admit_selected_local_installation(
      1,
      name => name == "directory",
      () => 0,
    ),
  )
}

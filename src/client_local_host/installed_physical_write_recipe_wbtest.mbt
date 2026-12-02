///|
fn physical_write_recipe_fixture(
  physical : @execution.ExecutionCapacity,
  request~ : Int32 = 100000,
  preview~ : Int32 = 1000000,
  response~ : Int32 = 2,
  control~ : Int32 = 0,
  request_construction~ : @execution.ExecutionCapacity? = None,
) -> Result[Array[@execution.ExecutionCapacity], ClientInstalledManagedRunIssue] {
  installed_physical_write_recipe_capacities(
    100000,
    10000,
    16,
    preview,
    100000,
    64,
    request,
    100000,
    response,
    1000000,
    512,
    16,
    physical,
    control_wire_bytes=if control == 0 { None } else { Some(control) },
    request_construction~,
  )
}

///|
test "file row keeps its original request peak without a duplicate Preview envelope" {
  let physical = @execution.execution_capacity(10L, 20L).unwrap()
  let request = @execution.execution_capacity(17L, 29L).unwrap()
  let old = physical_write_recipe_fixture(physical).unwrap()
  let combined = physical_write_recipe_fixture(
    physical,
    request_construction=Some(request),
  ).unwrap()
  let narrow_preview = physical_write_recipe_fixture(
    physical,
    preview=10000,
    request_construction=Some(request),
  ).unwrap()
  for index in [0, 1, 3, 4, 5] {
    assert_eq(
      @execution.execution_capacity_retained_bytes(combined[index]),
      @execution.execution_capacity_retained_bytes(old[index]),
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(combined[index]),
      @execution.execution_capacity_execution_bytes(old[index]),
    )
  }
  assert_eq(
    @execution.execution_capacity_retained_bytes(combined[2]),
    @execution.execution_capacity_retained_bytes(old[2]) + 17L,
  )
  let row = local_file_store_json_capacity(100000, 10000, 16).unwrap()
  let exact = standard_create_sequence_pair_capacity(row, row).unwrap()
  assert_eq(
    @execution.execution_capacity_execution_bytes(combined[2]),
    @execution.execution_capacity_execution_bytes(exact) + 29L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(narrow_preview[2]),
    @execution.execution_capacity_execution_bytes(combined[2]),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(narrow_preview[0]) <
    @execution.execution_capacity_retained_bytes(combined[0]),
  )
}

///|
test "installed physical writer Preview quote is independent of recovery" {
  let preview = installed_physical_write_preview_capacity(16777216, 100000, 64).unwrap()
  let recovery = local_file_store_json_capacity(16777216, 100000, 64).unwrap()
  let combined = standard_create_sequence_pair_capacity(preview, recovery).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(preview), 201372080L)
  assert_eq(@execution.execution_capacity_execution_bytes(preview), 335589808L)
  assert_eq(@execution.execution_capacity_execution_bytes(combined), 536961888L)
  assert_true(
    @execution.execution_capacity_execution_bytes(combined) >
    client_local_execution_byte_ceiling(),
  )
  assert_true(installed_physical_write_preview_capacity(0, 100000, 64) is None)
}

///|
test "file constructor keeps real decode peak without retaining completed parser aliases" {
  let output = @execution.execution_capacity(17L, 29L).unwrap()
  let original = installed_file_effect_constructor_capacity(
    output, 1048576, 16384, 32,
  ).unwrap()
  let decoder = installed_json_effect_request_construction_capacity(
    output, 1048576, 16384, 32,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(original), 17L)
  assert_eq(
    @execution.execution_capacity_execution_bytes(original),
    @execution.execution_capacity_execution_bytes(decoder),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(original) > 1048576L,
  )
  assert_true(
    installed_file_effect_constructor_capacity(output, 0, 16384, 32)
    is Err(Unsupported),
  )
  assert_true(
    installed_file_effect_constructor_capacity(output, 1048576, 0, 32)
    is Err(Unsupported),
  )
}

///|
test "physical writer recipe retains original constructor and unchanged capture/control siblings" {
  let first = @execution.execution_capacity(1234L, 5678L).unwrap()
  let second = @execution.execution_capacity(1235L, 5680L).unwrap()
  let a = physical_write_recipe_fixture(first).unwrap()
  let b = physical_write_recipe_fixture(second).unwrap()
  assert_eq(a.length(), 6)
  assert_eq(@execution.execution_capacity_retained_bytes(a[3]), 1234L)
  assert_eq(@execution.execution_capacity_execution_bytes(a[3]), 5678L)
  assert_eq(@execution.execution_capacity_retained_bytes(b[3]), 1235L)
  assert_eq(@execution.execution_capacity_execution_bytes(b[3]), 5680L)
  for index in [0, 1, 2, 4, 5] {
    assert_eq(
      @execution.execution_capacity_retained_bytes(a[index]),
      @execution.execution_capacity_retained_bytes(b[index]),
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(a[index]),
      @execution.execution_capacity_execution_bytes(b[index]),
    )
  }
  assert_true(@execution.execution_capacity_retained_bytes(a[4]) >= 2000000L)
}

///|
test "physical writer refuses invalid bounds and retains full failed request envelope" {
  let physical = @execution.execution_capacity(10L, 20L).unwrap()
  assert_true(
    physical_write_recipe_fixture(physical, request=0) is Err(Unsupported),
  )
  assert_true(
    physical_write_recipe_fixture(physical, response=0) is Err(Unsupported),
  )
  assert_true(
    physical_write_recipe_fixture(physical, control=-1) is Err(Unsupported),
  )
  assert_true(
    physical_write_recipe_fixture(physical, control=1000001) is Err(Unsupported),
  )
  let narrow = physical_write_recipe_fixture(physical, request=10).unwrap()
  let wide = physical_write_recipe_fixture(physical, request=100).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(narrow[2]) > 100000L,
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(wide[2]) >
    @execution.execution_capacity_execution_bytes(narrow[2]),
  )
}

///|
test "whole Preview remains captured once while row requests keep only returned retention" {
  let physical = @execution.execution_capacity(10L, 20L).unwrap()
  let small = physical_write_recipe_fixture(physical, preview=10000).unwrap()
  let large = physical_write_recipe_fixture(physical).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(large[0]) >
    @execution.execution_capacity_retained_bytes(small[0]),
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(large[2]),
    @execution.execution_capacity_retained_bytes(small[2]),
  )
  // Preserve the original complete construction/failure peak. Failed input
  // aliases stay on this SAME constructor until real cleanup, even though
  // successful per-row request DATA cannot own a second whole Preview.
  assert_true(
    @execution.execution_capacity_execution_bytes(large[2]) >
    @execution.execution_capacity_execution_bytes(small[2]),
  )
  let input = local_file_store_json_capacity(100000, 10000, 16).unwrap()
  let request = local_file_store_json_capacity(100000, 10000, 16).unwrap()
  let preview = local_file_store_json_capacity(1000000, 100000, 64).unwrap()
  let complete = standard_create_sum_capacities(
    [input, preview, request],
    sequential_workspace=true,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(large[2]),
    @execution.execution_capacity_retained_bytes(input) +
    @execution.execution_capacity_retained_bytes(request),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(large[2]),
    @execution.execution_capacity_execution_bytes(complete),
  )
  for index in [1, 3, 4, 5] {
    assert_eq(
      @execution.execution_capacity_retained_bytes(large[index]),
      @execution.execution_capacity_retained_bytes(small[index]),
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(large[index]),
      @execution.execution_capacity_execution_bytes(small[index]),
    )
  }
}

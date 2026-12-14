///|
test "local forecasts use original row and text statistics without treating missing bytes as empty" {
  let measured : @execution.ValueUsage = {
    nodes: 10,
    text_bytes: 200,
    work: 0,
  }
  let memory = 2L *
    (10L * @execution.execution_capacity_node_bytes() + 200L * 8L)
  assert_eq(estimate_in_memory_relation_peaks(10, Some(measured), false), {
    memory_bytes: Some(memory),
    temporary_disk_bytes: Some(0L),
  })
  assert_eq(estimate_in_memory_relation_peaks(10, None, true), {
    memory_bytes: None,
    temporary_disk_bytes: Some(0L),
  })
  assert_eq(estimate_in_memory_relation_peaks(0, None, true), {
    memory_bytes: Some(0L),
    temporary_disk_bytes: Some(0L),
  })
  let more_rows = estimate_in_memory_relation_peaks(100, Some(measured), true)
  assert_true(more_rows.memory_bytes.unwrap() > memory)
}

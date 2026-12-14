///|
test "task resource peaks account for overlap and reuse each dimension independently" {
  let peaks = estimate_task_resource_peaks([
    {
      memory: [
        { count: Some(100L), bytes_per_item: Some(32L), },
        { count: Some(10L), bytes_per_item: Some(16L), },
      ],
      temporary_disk: [],
    },
    {
      memory: [{ count: Some(10L), bytes_per_item: Some(40L), }],
      temporary_disk: [
        { count: Some(50L), bytes_per_item: Some(16L), },
        { count: Some(8L), bytes_per_item: Some(25L), },
      ],
    },
  ])
  assert_eq(peaks, {
    memory_bytes: Some(3360L),
    temporary_disk_bytes: Some(1000L),
  })
}

///|
test "task resource peaks distinguish unknown phases from empty buffers" {
  assert_eq(estimate_task_resource_peaks([]), {
    memory_bytes: None,
    temporary_disk_bytes: None,
  })
  assert_eq(
    estimate_task_resource_peaks([
      {
        memory: [{ count: Some(0L), bytes_per_item: None, }],
        temporary_disk: [{ count: None, bytes_per_item: Some(128L), }],
      },
    ]),
    { memory_bytes: Some(0L), temporary_disk_bytes: None, },
  )
}

///|
test "task resource peaks preserve signed 64-bit boundaries without truncation" {
  let largest = { count: Some(9223372036854775807L), bytes_per_item: Some(1L), }
  assert_eq(
    estimate_task_resource_peaks([{ memory: [largest], temporary_disk: [], }]),
    {
      memory_bytes: Some(9223372036854775807L),
      temporary_disk_bytes: Some(0L),
    },
  )
  assert_eq(
    estimate_task_resource_peaks([
      {
        memory: [largest, { count: Some(1L), bytes_per_item: Some(1L), }],
        temporary_disk: [{ ..largest, bytes_per_item: Some(2L), }],
      },
    ]),
    { memory_bytes: None, temporary_disk_bytes: None, },
  )
}

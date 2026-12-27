///|
test "saved Model Project selection wins over an installed File source" {
  let project = "sha256:" + "1".repeat(64)
  let installed_reads = Ref(0)
  let selected : Result[String, NativeInstalledWholeModelResumeIssue] = select_native_recovered_model_source(
    Some(project),
    cid => Ok(cid),
    () => {
      installed_reads.val += 1
      Ok("installed-file")
    },
  )
  assert_true(selected is Ok(cid) && cid == project)
  assert_eq(installed_reads.val, 0)
}

///|
test "saved Model Project refusal cannot open an installed File source" {
  let installed_reads = Ref(0)
  fn read_installed() -> Result[String, NativeInstalledWholeModelResumeIssue] {
    installed_reads.val += 1
    Ok("installed-file")
  }
  let refused : Result[String, NativeInstalledWholeModelResumeIssue] = select_native_recovered_model_source(
    Some("sha256:" + "1".repeat(64)),
    _ => Err(WholeModelFile(RecoveredFilePreparation(Authority(CustodyLost)))),
    read_installed,
  )
  assert_true(
    refused
    is Err(WholeModelFile(RecoveredFilePreparation(Authority(CustodyLost)))),
  )
  assert_eq(installed_reads.val, 0)

  assert_true(
    select_native_recovered_model_source(
      None,
      _ => Ok("project"),
      read_installed,
    )
    is Ok("installed-file"),
  )
  assert_eq(installed_reads.val, 1)
}

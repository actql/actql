///|
pub(all) enum Issue {
  OutputLimit
  DeadlineExpired
  Unavailable
}

///|
priv suberror OutputLimitReached

///|
/// Read only the output of the original child. Neither command diagnostics nor
/// stderr can disclose a credential. Cancellation kills and reaps that child
/// before the task group returns.
pub async fn run(
  executable : String,
  arguments : ArrayView[String],
  environment : Map[String, String],
  output_bytes : Int32,
  timeout_ms : Int32,
) -> Result[Bytes, Issue] noraise {
  guard output_bytes > 0 && output_bytes < 2147483647 && timeout_ms > 0 else {
    return Err(Unavailable)
  }
  let output = FixedArray::make(output_bytes + 1, b'\x00')
  defer output.fill(b'\x00')
  let completed : Ref[Int32?] = Ref(None)
  try {
    @async.with_timeout(timeout_ms, () => {
      @async.with_task_group(group => {
        let child = @process.spawn(
          group,
          executable[:],
          arguments,
          extra_env=environment,
          stdin=Empty,
          stdout=Collect,
          stderr=Collect,
          cancel_handler=@process.hard_cancel(),
        )
        defer child.stdout.close()
        defer child.stderr.close()
        let diagnostics = group.spawn(() => {
          let scratch = FixedArray::make(output_bytes.min(1024), b'\x00')
          defer scratch.fill(b'\x00')
          let mut remaining = output_bytes
          while child.stderr.read_into(scratch.mut_view()) is count && count > 0 {
            guard count <= remaining else { raise OutputLimitReached }
            remaining -= count
          }
        })
        let mut used = 0
        while child.stdout.read_into(output.mut_view(start=used)) is count &&
              count > 0 {
          used += count
          guard used <= output_bytes else { raise OutputLimitReached }
        }
        let status = child.wait()
        diagnostics.wait()
        if status == 0 {
          completed.val = Some(used)
        }
      })
    })
    match completed.val {
      Some(used) => Ok(output.unsafe_reinterpret_as_bytes()[:used].to_owned())
      None => Err(Unavailable)
    }
  } catch {
    OutputLimitReached => Err(OutputLimit)
    @async.TimeoutError => Err(DeadlineExpired)
    _ => Err(Unavailable)
  }
}

///|
fn result_fresh_host_write(
  root : @local_filesystem.Root,
  name : String,
  wire : String,
) -> Unit raise {
  let writer = effect_finite_cli_ok(
    root.create_writer(name + ".stage", 65536L),
    "fresh.input.writer",
  )
  effect_finite_cli_ok(writer.append(@utf8.encode(wire)), "fresh.input.append")
  effect_finite_cli_ok(writer.seal(name), "fresh.input.seal") |> ignore
}

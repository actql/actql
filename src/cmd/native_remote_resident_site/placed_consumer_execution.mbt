///|
/// The ordinary placement recipient uses the configured mTLS control client
/// and the original Direct receiver's Journal and Root. Bearer-only clients
/// cannot use this read.
fn holder_placed_input_installed(
  matches : @argparse.Matches,
) -> Bool raise CommandStop {
  optional(matches, "control-cert") is Some(_) &&
  optional(matches, "control-key") is Some(_) &&
  optional(matches, "retained-input-root") is Some(_) &&
  retained_input_delegation(matches) is Some(_)
}

///|
fn execute_holder_placed(
  matches : @argparse.Matches,
  environment : SiteEnvironment,
  execution : @resident_host.ResidentExecution,
  admission : @resident_host.ResidentRunAdmission,
  configuration : @resident_host.ResidentSourceComputeConfiguration?,
  resources : HolderOutputResources,
  attempt : String,
  claimant : String,
  current_time : () -> String,
  observer : ((String) -> Bool)?,
  retained : Ref[@resident_host.ResidentRetainedConsumer?],
) -> Result[@resident_host.ResidentExecuted, HolderExecutionFailure]? raise CommandStop {
  guard holder_placed_input_installed(matches) &&
    configuration is Some(configuration) &&
    resources.retained_root is Some(root) else {
    return None
  }
  let mut sequence = 0L
  let now_ms = () => @env.now().reinterpret_as_int64()
  let challenge = () => {
    sequence += 1L
    holder_effect_resume_query_id(attempt + ":" + claimant, now_ms(), sequence)
  }
  let limits : @output.NativeRemoteStandardTransferBindingLimits = {
    max_binding_bytes: 1048576,
    max_chunks: 65536,
    max_manifest_bytes: 1048576,
    max_referenced_bytes: resources.retained_max_bytes,
  }
  let consumer = match
    @resident_host.prepare_resident_placed_consumer_from_attempt(
      attempt,
      admission,
      environment.site,
      environment.journal,
      resources.transfer_journal,
      root,
      resources.control,
      resources.observation_url,
      () => start_timestamp(matches),
      now_ms,
      challenge,
      limits,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return None
    Err(issue) => return Some(Err(Placed(issue)))
  }
  retained.val = Some(consumer)
  Some(
    consumer
    .execute(
      environment.journal,
      execution,
      admission,
      configuration,
      retained_consumer_input_limits(),
      claimant,
      current_time,
      observer,
      borrow_observe=() => {
        holder_checkpoint(resources)("retained-consumer-borrowed")
      },
    )
    .map_err(issue => Placed(issue)),
  )
}

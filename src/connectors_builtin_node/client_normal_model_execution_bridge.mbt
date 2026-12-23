///|
/// Standard Model-attempt transfer DATA for the installed Node provider.
/// Explicit caller-supplied wire limits still enter the existing writer unchanged.
#export_name("clientProgramStandardInferModelTransferBytes")
pub fn client_program_standard_infer_model_transfer_bytes(
  max_attempts : Int64,
) -> Int64 {
  let per_attempt = @infer_host.standard_model_attempt_transfer_bytes()
  if max_attempts <= 0L || max_attempts > 9007199254740991L / per_attempt {
    -1L
  } else {
    max_attempts * per_attempt
  }
}

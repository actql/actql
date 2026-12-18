///|
/// Durably remove one original generation. Absence is idempotent and a
/// replacement generation remains untouched.
pub fn Root::reclaim_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  guard valid_object_name(name) else { return Err(InvalidName) }
  self.reclaim_original_generation(name, generation)
}

///|
pub fn Root::reclaim_file_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  guard valid_file_component(name) else { return Err(InvalidName) }
  self.reclaim_original_generation(name, generation)
}

///|
fn Root::reclaim_original_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  guard generation.size >= 0L else { return Err(GenerationMismatch) }
  self.reclaim_named_generation(name, generation)
}

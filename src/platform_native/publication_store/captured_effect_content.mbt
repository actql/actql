///|
/// The original admitted producer or saved Content candidate for this Effect.
pub(all) enum NativeEffectContentOriginal {
  Captured(@publication.CapturedContentReference)
  Generated(@publication.GeneratedContentReference)
  SavedGenerated(@publication.StoredGeneratedContentReference)
}

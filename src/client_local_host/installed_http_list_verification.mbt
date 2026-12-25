///|
/// A Form or schema verification retains this data page's original continuation.
pub fn InstalledHttpSourcePosition::verify_after_page(
  self : Self,
  request : InstalledHttpSourceRequest,
) -> Self {
  match self {
    Done => Verify(request, FinishAfterVerification)
    Cursor(cursor) => Verify(request, NextAfterVerification(Some(cursor)))
    More => Verify(request, NextAfterVerification(None))
    EmptyTail(_) | Verify(_) => self
  }
}

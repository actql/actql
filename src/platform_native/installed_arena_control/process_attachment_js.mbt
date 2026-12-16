///|
// Presence fences in-process access. The retirement probe retains the natural
// process owner and observes that owner's confirmed close.
priv struct InstalledProcessAttachment {
  is_closed : () -> Bool
}

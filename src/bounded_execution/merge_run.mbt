///|
pub(all) enum MergeSide {
  MergeLeft
  MergeRight
}

///|
pub(all) enum MergeChoice {
  DrainSide(MergeSide)
  CompareHeads(Int32, Int32)
}

///|
/// Positions for merging adjacent sorted runs. Owners choose when to debit
/// comparison and movement and keep custody of their own buffers.
struct MergeRun {
  mut width : Int32
  mut start : Int32
  mut middle : Int32
  mut end : Int32
  mut left : Int32
  mut right : Int32
  mut write : Int32
}

///|
pub fn merge_run() -> MergeRun {
  { width: 1, start: 0, middle: 0, end: 0, left: 0, right: 0, write: 0, }
}

///|
pub fn MergeRun::reset_width(self : Self) -> Unit {
  self.width = 1
}

///|
pub fn MergeRun::start_pass(self : Self, count : Int32) -> Bool {
  guard self.width < count else { return false }
  self.start = 0
  true
}

///|
pub fn MergeRun::begin(self : Self, count : Int32) -> Bool {
  guard self.start < count else { return false }
  self.middle = self.start + Int32::min(self.width, count - self.start)
  self.end = self.middle + Int32::min(self.width, count - self.middle)
  self.left = self.start
  self.right = self.middle
  self.write = self.start
  true
}

///|
pub fn MergeRun::finish_pass(self : Self, count : Int32) -> Unit {
  self.width = if self.width > count / 2 { count } else { self.width * 2 }
}

///|
pub fn MergeRun::finish_run(self : Self) -> Bool {
  guard self.write >= self.end else { return false }
  self.start = self.end
  true
}

///|
pub fn MergeRun::choice(self : Self) -> MergeChoice {
  if self.left >= self.middle {
    DrainSide(MergeRight)
  } else if self.right >= self.end {
    DrainSide(MergeLeft)
  } else {
    CompareHeads(self.left, self.right)
  }
}

///|
pub fn MergeRun::take(self : Self, side : MergeSide) -> (Int32, Int32) {
  let next = match side {
    MergeLeft => {
      let current = self.left
      self.left += 1
      current
    }
    MergeRight => {
      let current = self.right
      self.right += 1
      current
    }
  }
  let destination = self.write
  self.write += 1
  (next, destination)
}

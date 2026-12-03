///|
/// Map::capacity() was deprecated in MoonBit 1.0.0-rc1.
/// When it is removed, replace it with bucket tracking based on the maximum entry count.
pub fn[K, V] map_bucket_capacity(map : Map[K, V]) -> Int32 {
  map.capacity()
}

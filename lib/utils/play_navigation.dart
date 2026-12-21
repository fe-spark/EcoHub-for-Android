/// 播放页本地影片 ID 校验
class PlayNavigation {
  static bool isLocalFilmId(String id) {
    final text = id.trim();
    if (text.isEmpty || text.contains(':')) return false;
    final value = int.tryParse(text);
    return value != null && value > 0;
  }
}

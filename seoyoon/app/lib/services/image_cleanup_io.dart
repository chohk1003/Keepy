import 'dart:io';

/// 받은 사진 한 장을 지우고, 안드로이드에서는 image_picker 가 앱 캐시에 남긴
/// 사진 찌꺼기까지 정리한다 (MP4 · NFR-05: 원본 사진 미저장).
///
/// image_picker(Android)는 고른 사진을 앱 캐시에 **복사**하고, 크기를 줄이면
/// 줄인 사진을 **또 하나** 만든다. 그래서 받은 파일 한 장만 지우면 복사본이 남는다.
/// 캐시 폴더는 받은 파일 경로에서 찾는다 (…/<패키지>/cache/…) — 네이티브 코드나 패키지를 더하지 않는다.
Future<void> deleteFile(String path) async {
  await _delete(File(path));
  if (!Platform.isAndroid) return;
  final cache = cacheDirOf(path);
  if (cache != null) await sweepPickerCache(cache);
}

/// '/data/user/0/<패키지>/cache/…' → '/data/user/0/<패키지>/cache'. 찾지 못하면 null.
Directory? cacheDirOf(String path) {
  final parts = path.split('/');
  final i = parts.lastIndexOf('cache');
  if (i < 2) return null;
  return Directory(parts.sublist(0, i + 1).join('/'));
}

const _uuid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}';

/// image_picker 가 만드는 이름만: 'UUID-숫자.jpg'(카메라), 'UUID/'(갤러리 복사 폴더),
/// 'scaled_…'(크기 줄인 사진), 'image_picker…'(예전 버전). 다른 캐시 파일은 건드리지 않는다.
final _pickerFile = RegExp('^(?:$_uuid-?[0-9]*|scaled_.+|image_picker.+)\\.(?:jpe?g|png|webp|heic|gif)\$', caseSensitive: false);
final _pickerDir = RegExp('^$_uuid\$');
final _image = RegExp(r'\.(?:jpe?g|png|webp|heic|gif)$', caseSensitive: false);

/// [cache] 바로 아래의 image_picker 사진·폴더를 지운다. 지운 파일 수를 돌려준다.
Future<int> sweepPickerCache(Directory cache) async {
  var removed = 0;
  try {
    if (!await cache.exists()) return 0;
    await for (final entry in cache.list(followLinks: false)) {
      final name = entry.uri.pathSegments.where((p) => p.isNotEmpty).last;
      if (entry is File && _pickerFile.hasMatch(name)) {
        if (await _delete(entry)) removed++;
      } else if (entry is Directory && _pickerDir.hasMatch(name)) {
        await for (final child in entry.list(followLinks: false)) {
          if (child is File && _image.hasMatch(child.path)) {
            if (await _delete(child)) removed++;
          }
        }
        // 비었을 때만 폴더를 지운다 (사진이 아닌 파일이 있으면 그대로 둔다)
        if (!await entry.list(followLinks: false).any((_) => true)) await _delete(entry);
      }
    }
  } on FileSystemException {
    // 캐시를 못 읽어도 인식 흐름은 그대로 간다.
  }
  return removed;
}

Future<bool> _delete(FileSystemEntity entry) async {
  try {
    if (await entry.exists()) {
      await entry.delete();
      return true;
    }
  } on FileSystemException {
    // 이미 지워졌거나 접근할 수 없는 임시 파일 — 무시한다.
  }
  return false;
}

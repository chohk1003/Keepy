import 'dart:io';

import 'package:flutter/foundation.dart';

/// 촬영·선택으로 생긴 사진 찌꺼기를 지운다 (NFR-05, 도현님 구현 이식).
///
/// `image_picker_android`는 카메라 결과를 `UUID-숫자.jpg`로, 갤러리 복사본을
/// `UUID/` 폴더 안에 만든다. 취소한 카메라 인텐트는 `XFile` 없이 파일만
/// 남기기도 한다. 그래서 **고른 파일 한 장을 지우는 것으로는 부족하다.**
///
/// 고르기 **전** 목록을 찍어 두고(`snapshot`), 끝난 뒤 그 사이에 새로 생긴
/// 것과 실제로 받은 파일만 지운다. 사용자의 다른 캐시 파일은 건드리지 않는다.
class PickerCache {
  const PickerCache(this.directory);

  final Directory directory;

  static const _uuid =
      '[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
      '[89ab][0-9a-f]{3}-[0-9a-f]{12}';

  /// 갤러리 복사본이 들어가는 폴더
  static final RegExp _galleryDir = RegExp('^$_uuid\$');

  /// 카메라가 만든 사진 파일
  static final RegExp _cameraFile = RegExp('^$_uuid-?[0-9]+[.]jpg\$');

  /// picker가 만든 것으로 보이는 항목만 훑는다.
  Stream<FileSystemEntity> get _entries =>
      directory.list(followLinks: false).where((e) {
        final name = e.uri.pathSegments.where((p) => p.isNotEmpty).last;
        return (e is File && _cameraFile.hasMatch(name)) ||
            (e is Directory && _galleryDir.hasMatch(name));
      });

  /// 고르기 전 상태
  Future<Set<String>> snapshot() async {
    try {
      return await _entries.map((e) => e.path).toSet();
    } on FileSystemException {
      return const {};
    }
  }

  /// [before] 이후 새로 생긴 것과 [picked]로 받은 파일을 지운다.
  Future<void> clean(Set<String> before, Iterable<String> picked) async {
    final returned = picked.toSet();
    try {
      await for (final entry in _entries) {
        final fresh = !before.contains(entry.path);
        if (entry is File && (fresh || returned.contains(entry.path))) {
          await _delete(entry);
        } else if (entry is Directory) {
          var ours = fresh;
          await for (final child in entry.list(followLinks: false)) {
            if (child is File && (fresh || returned.contains(child.path))) {
              ours = true;
              await _delete(child);
            }
          }
          // 빈 폴더만 지운다. 폴더 트리를 통째로 지우지 않는다.
          if (ours && !await entry.list(followLinks: false).any((_) => true)) {
            await _delete(entry);
          }
        }
      }
    } on FileSystemException {
      debugPrint('[ocr] 임시 사진 정리 실패');
    }
  }

  Future<void> _delete(FileSystemEntity entry) async {
    try {
      await entry.delete();
    } on FileSystemException {
      debugPrint('[ocr] 임시 사진 정리 실패');
    }
  }
}

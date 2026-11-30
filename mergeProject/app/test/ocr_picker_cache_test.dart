import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/pages/ocr/picker_cache.dart';

/// 촬영 원본을 기기에 남기지 않는다 (NFR-05).
///
/// `image_picker`가 캐시에 만드는 이름 규칙을 흉내 내서, 정리기가
/// **그 사이에 새로 생긴 것만** 지우고 사용자의 다른 파일은 두는지 본다.
void main() {
  late Directory dir;
  late PickerCache cache;

  const uuidA = '0f3a1b2c-1d4e-4f6a-9b2c-1234567890ab';
  const uuidB = '7c2e9d10-aa31-4bb2-8c45-fedcba987654';
  const uuidC = '2b9f4e71-3c5d-4a88-bd01-0a1b2c3d4e5f';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('keepy_ocr_test');
    cache = PickerCache(dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  File touch(String name) => File('${dir.path}${Platform.pathSeparator}$name')
    ..createSync(recursive: true)
    ..writeAsStringSync('x');

  test('이번에 찍은 사진을 지운다', () async {
    final before = await cache.snapshot();
    final shot = touch('$uuidA-1.jpg');

    await cache.clean(before, [shot.path]);

    expect(shot.existsSync(), isFalse);
  });

  test('갤러리 복사본이 든 폴더까지 지운다', () async {
    final before = await cache.snapshot();
    final copy = touch('$uuidB${Platform.pathSeparator}image.jpg');

    await cache.clean(before, [copy.path]);

    expect(copy.existsSync(), isFalse);
    expect(Directory('${dir.path}${Platform.pathSeparator}$uuidB').existsSync(),
        isFalse);
  });

  test('취소된 카메라가 남긴 파일도 지운다 — 받은 경로가 없어도', () async {
    final before = await cache.snapshot();
    final orphan = touch('$uuidC-2.jpg');

    // picked 가 비어 있다 = XFile 을 못 받았다
    await cache.clean(before, const []);

    expect(orphan.existsSync(), isFalse);
  });

  test('고르기 전부터 있던 사진은 건드리지 않는다', () async {
    final old = touch('$uuidA-9.jpg');
    final before = await cache.snapshot();
    final shot = touch('$uuidB-1.jpg');

    await cache.clean(before, [shot.path]);

    expect(shot.existsSync(), isFalse, reason: '이번 것은 지운다');
    expect(old.existsSync(), isTrue, reason: '전부터 있던 것은 둔다');
  });

  test('picker 가 만든 이름이 아니면 새로 생겼어도 두지 않고 지나간다', () async {
    final before = await cache.snapshot();
    final note = touch('note.txt');
    final other = touch('my_photos${Platform.pathSeparator}a.jpg');

    await cache.clean(before, const []);

    expect(note.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
  });

  test('폴더가 없어도 터지지 않는다', () async {
    final gone = PickerCache(
      Directory('${dir.path}${Platform.pathSeparator}없는폴더'),
    );
    expect(await gone.snapshot(), isEmpty);
    await gone.clean(const {}, const []); // 예외가 나지 않으면 통과
  });
}

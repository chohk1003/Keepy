import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/data/task_store.dart';
import 'package:keepy/state/app_state.dart';

/// 메모리 저장소 (shared_preferences 없이). 설정만 왕복시키면 되므로 할 일·기록은 비워 둔다.
class _MemStore implements TaskStore {
  List<Map<String, Object?>> tasks = [];
  List<Map<String, Object?>> log = [];
  Map<String, Object?> settings = {};

  /// 항상 true → AppState 가 샘플을 만들지 않고 이 저장소에서 읽는다
  @override
  bool get hasData => true;

  @override
  List<Map<String, Object?>> readTasks() => tasks;

  @override
  List<Map<String, Object?>> readLog() => log;

  @override
  Map<String, Object?> readSettings() => settings;

  @override
  Future<void> write({
    required List<Map<String, Object?>> tasks,
    required List<Map<String, Object?>> log,
    required Map<String, Object?> settings,
  }) async {
    this.tasks = tasks;
    this.log = log;
    this.settings = settings;
  }
}

void main() {
  test('강좌 이름: 빈 이름은 버리고 앞뒤 공백은 떼어 둔다', () {
    final s = AppState(store: null, seed: false);
    s.setEclassCourseNames(const <String, String>{
      'V000003': '  운영체제 ',
      'V000009': '   ',
    });

    expect(s.eclassCourseNames, <String, String>{'V000003': '운영체제'});
  });

  test('강좌 이름은 기기에 저장되고 다시 켜도 남는다 (다음 가져오기에 쓰인다)', () async {
    final store = _MemStore();
    final first = AppState(store: store, seed: false);
    first.setEclassCourseNames(const <String, String>{'V000003': '운영체제'});
    await first.flush();
    first.dispose();

    expect(store.settings['eclassCourseNames'], <String, String>{
      'V000003': '운영체제',
    });

    final second = AppState(store: store, seed: false);
    expect(second.eclassCourseNames, <String, String>{'V000003': '운영체제'});
    second.dispose();
  });

  test('저장된 설정이 망가져 있어도 (문자열·숫자) 이름은 비어 있을 뿐 예외는 없다', () {
    final store = _MemStore()
      ..settings = <String, Object?>{
        'eclassCourseNames': <String, Object?>{'V000003': 7, 'V000004': '운영체제'},
      };
    final s = AppState(store: store, seed: false);

    expect(s.eclassCourseNames, <String, String>{'V000004': '운영체제'});
    s.dispose();
  });
}

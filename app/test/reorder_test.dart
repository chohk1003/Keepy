import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/models/task.dart';
import 'package:keepy/state/app_state.dart';
import 'package:keepy/util/dates.dart';

/// 끌어서 순서 바꾸기 (서윤님 편집 모드 이식).
///
/// 자리값은 **이 기기에만** 둔다 — 설정과 같은 자리라 Firestore 로 올라가지 않는다.
void main() {
  late AppState s;
  late DateTime today;

  setUp(() {
    s = AppState(seed: false);
    today = dayOf(s.now);
  });
  tearDown(() => s.dispose());

  List<String> titles(List<Task> list) => [for (final t in list) t.title];

  /// 기한이 하루씩 다른 할 일 셋 — 날짜순이면 가·나·다
  void three() {
    s.add('가', due: today);
    s.add('나', due: addDays(today, 1));
    s.add('다', due: addDays(today, 2));
  }

  test('손대기 전에는 날짜순 그대로다', () {
    three();
    expect(titles(s.ofStatus(TaskStatus.pending)), ['가', '나', '다']);
    expect(s.manualOrder, isEmpty);
  });

  test('맨 앞을 맨 뒤로 옮긴다', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, 0, 2);
    expect(titles(s.ofStatus(TaskStatus.pending)), ['나', '다', '가']);
  });

  test('맨 뒤를 맨 앞으로 옮긴다', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, 2, 0);
    expect(titles(s.ofStatus(TaskStatus.pending)), ['다', '가', '나']);
  });

  test('제자리에 놓으면 아무것도 바뀌지 않는다', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, 1, 1);
    expect(titles(s.ofStatus(TaskStatus.pending)), ['가', '나', '다']);
    expect(s.manualOrder, isEmpty, reason: '건드리지 않았으면 자리값도 안 생긴다');
  });

  test('범위를 벗어난 입력은 무시한다', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, -1, 0);
    s.reorder(ids, 9, 0);
    expect(titles(s.ofStatus(TaskStatus.pending)), ['가', '나', '다']);
  });

  test('바꾼 뒤에 추가한 할 일은 날짜순으로 뒤에 붙는다', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, 0, 2); // 나·다·가
    s.add('라', due: today);

    final after = titles(s.ofStatus(TaskStatus.pending));
    expect(after.sublist(0, 3), ['나', '다', '가']);
    expect(after.last, '라');
  });

  test('날짜순으로 되돌리기', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, 0, 2);
    expect(titles(s.ofStatus(TaskStatus.pending)), ['나', '다', '가']);

    s.clearManualOrder();
    expect(s.manualOrder, isEmpty);
    expect(titles(s.ofStatus(TaskStatus.pending)), ['가', '나', '다']);
  });

  test('한 구역을 바꿔도 다른 구역 차례는 그대로다', () {
    three();
    // 완료 구역에도 둘
    final a = s.add('완료1', due: today);
    final b = s.add('완료2', due: addDays(today, 1));
    s.setDone(a, true);
    s.setDone(b, true);

    final pending = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    final doneBefore = titles(s.ofStatus(TaskStatus.done));
    s.reorder(pending, 0, 2);

    expect(titles(s.ofStatus(TaskStatus.pending)), ['나', '다', '가']);
    expect(titles(s.ofStatus(TaskStatus.done)), doneBefore);
  });

  test('자리값은 설정에 저장된다 — 할 일 문서가 아니라', () {
    three();
    final ids = [for (final t in s.ofStatus(TaskStatus.pending)) t.id];
    s.reorder(ids, 0, 2);

    // 할 일 JSON 에는 순서 관련 필드가 없다 (Firestore 로 올라가지 않는다)
    for (final t in s.tasks) {
      expect(t.toJson().keys, isNot(contains('order')));
    }
    expect(s.manualOrder.length, 3);
  });
}

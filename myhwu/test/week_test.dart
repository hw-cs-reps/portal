import 'package:flutter_test/flutter_test.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:myhwu/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('teaching week counts from the semester start', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance());
    state.campuses = [
      Campus(
        id: 'edinburgh',
        name: 'Edinburgh',
        semesters: [Semester(name: 'Semester 1', start: DateTime(2026, 9, 14), weeks: 12)],
      ),
    ];
    expect(state.teachingWeek(DateTime(2026, 9, 14)), 'Week 1 · Semester 1');
    expect(state.teachingWeek(DateTime(2026, 9, 28)), 'Week 3 · Semester 1');
    expect(state.teachingWeek(DateTime(2026, 9, 1)), isNull);
    expect(state.teachingWeek(DateTime(2027, 1, 30)), isNull);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myhwu/data/models.dart';
import 'package:myhwu/widgets/common.dart';

Map<String, dynamic> _json(String f) =>
    jsonDecode(File('assets/content/$f').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('every content file parses', () {
    final groups = [for (final g in _json('links.json')['groups'] as List) LinkGroup.fromJson(g)];
    expect(groups, isNotEmpty);
    for (final l in groups.expand((g) => g.links)) {
      expect(Uri.parse(l.url).scheme, 'https', reason: l.title);
    }
    expect([for (final c in _json('contacts.json')['contacts'] as List) Contact.fromJson(c)], isNotEmpty);
    expect([for (final c in _json('campuses.json')['campuses'] as List) Campus.fromJson(c)].length, 6);
    expect([
      for (final a in _json('announcements.json')['announcements'] as List) Announcement.fromJson(a),
    ], isNotEmpty);
    expect([for (final g in _json('guides.json')['guides'] as List) Guide.fromJson(g)].first.steps, isNotEmpty);
    MacsInfo.fromJson(_json('macs.json'));
  });

  test('MACS jump command uses the username', () {
    final macs = MacsInfo.fromJson(_json('macs.json'));
    expect(macs.jumpCommand(' aa123 '), 'ssh -J aa123@sshgw.hw.ac.uk:44788 aa123@ssh.macs.hw.ac.uk');
    expect(macs.jumpCommand(''), contains('<username>@sshgw'));
  });

  test('link subtitle falls back to a short address', () {
    const l = LinkItem(title: 'x', url: 'https://www.hwunion.com/');
    expect(l.subtitle, 'hwunion.com');
  });

  test('due dates read naturally', () {
    final now = DateTime(2026, 12, 18, 9);
    expect(formatDue(DateTime(2026, 12, 18, 23, 59), now: now), 'Today · 23:59');
    expect(formatDue(DateTime(2026, 12, 19, 17), now: now), 'Tomorrow · 17:00');
    expect(formatDue(DateTime(2026, 12, 22, 12), now: now), 'Tue 22 Dec · 12:00');
    expect(formatDue(null), 'No due date');
  });
}

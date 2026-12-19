import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import 'models.dart';

/// Loads the community content (links, contacts, guides...).
///
/// Each file is fetched from the GitHub repo first, so fixing a link is a pull
/// request rather than an app release, and falls back to the copy bundled in
/// the app when offline or when the remote file is broken.
class ContentRepository {
  ContentRepository({http.Client? client}) : _client = client ?? http.Client();

  static const remoteBase =
      'https://raw.githubusercontent.com/AdamAlNajar/MYHWU-Unofficial/master/myhwu/assets/content';

  final http.Client _client;
  final Map<String, Map<String, dynamic>> _cache = {};

  Future<Map<String, dynamic>> _load(String file) async {
    final cached = _cache[file];
    if (cached != null) return cached;
    Map<String, dynamic>? data;
    try {
      final res = await _client.get(Uri.parse('$remoteBase/$file')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (_) {
      // Offline or bad JSON: use the bundled copy.
    }
    data ??= jsonDecode(await rootBundle.loadString('assets/content/$file')) as Map<String, dynamic>;
    return _cache[file] = data;
  }

  void clearCache() => _cache.clear();

  Future<List<LinkGroup>> linkGroups() async => [
    for (final g in (await _load('links.json'))['groups'] as List) LinkGroup.fromJson(g as Map<String, dynamic>),
  ];

  Future<List<Contact>> contacts() async => [
    for (final c in (await _load('contacts.json'))['contacts'] as List) Contact.fromJson(c as Map<String, dynamic>),
  ];

  Future<List<Campus>> campuses() async => [
    for (final c in (await _load('campuses.json'))['campuses'] as List) Campus.fromJson(c as Map<String, dynamic>),
  ];

  Future<List<Announcement>> announcements() async => [
    for (final a in (await _load('announcements.json'))['announcements'] as List)
      Announcement.fromJson(a as Map<String, dynamic>),
  ];

  Future<MacsInfo> macs() async => MacsInfo.fromJson(await _load('macs.json'));

  Future<List<Guide>> guides() async => [
    for (final g in (await _load('guides.json'))['guides'] as List) Guide.fromJson(g as Map<String, dynamic>),
  ];
}

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'study.dart';

/// The AI the student picks for the study helper. Every option uses the
/// student's own account: MyHWU has no AI account of its own.
enum AiProvider {
  claude(
    'Claude',
    'Anthropic',
    'https://claude.ai/new',
    apiKeys: true,
    keyPage: 'https://platform.claude.com/settings/keys',
  ),
  chatgpt('ChatGPT', 'OpenAI', 'https://chatgpt.com/', apiKeys: true, keyPage: 'https://platform.openai.com/api-keys'),
  gemini(
    'Gemini',
    'Google',
    'https://gemini.google.com/app',
    apiKeys: true,
    keyPage: 'https://aistudio.google.com/apikey',
  ),
  copilot(
    'HW Copilot',
    'Microsoft 365 Copilot with your Heriot-Watt account',
    'https://m365.cloud.microsoft/chat',
    apiKeys: false,
  );

  const AiProvider(this.label, this.maker, this.website, {required this.apiKeys, this.keyPage});

  final String label;
  final String maker;

  /// Where the student chats with their own account.
  final String website;

  /// Whether the provider has a personal API key the app can use for an
  /// in-app chat. Copilot doesn't for students: it goes through their own
  /// Microsoft 365 sign-in instead.
  final bool apiKeys;
  final String? keyPage;
}

class AiError implements Exception {
  AiError(this.message);

  final String message;

  @override
  String toString() => message;
}

class ChatTurn {
  const ChatTurn({required this.fromUser, required this.text});

  final bool fromUser;
  final String text;
}

/// Keeps API keys in the phone's secure storage (Keychain on iOS, encrypted
/// storage on Android). They're only sent to the provider they belong to.
class AiKeys {
  AiKeys([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  // On Linux the key goes in the desktop's keyring (GNOME Keyring or
  // KWallet); without one running, secure storage fails.
  static Never _noKeyring(Object e) => throw AiError(
    'Couldn\'t use this device\'s secure key storage. On Linux, make sure a keyring '
    '(GNOME Keyring or KWallet) is running. ($e)',
  );

  Future<String?> read(AiProvider p) async {
    try {
      return await _s.read(key: 'ai_key_${p.name}');
    } catch (e) {
      return null; // Treated as "no key saved"; saving explains the problem.
    }
  }

  Future<void> write(AiProvider p, String key) async {
    try {
      await _s.write(key: 'ai_key_${p.name}', value: key.trim());
    } catch (e) {
      _noKeyring(e);
    }
  }

  Future<void> delete(AiProvider p) async {
    try {
      await _s.delete(key: 'ai_key_${p.name}');
    } catch (_) {
      // Nothing saved to remove.
    }
  }

  Future<void> deleteAll() async {
    for (final p in AiProvider.values) {
      await delete(p);
    }
  }
}

/// A chat with one of the API providers, straight from the phone.
abstract class AiClient {
  AiClient(this.key, {http.Client? client}) : http_ = client ?? http.Client();

  final String key;
  final http.Client http_;

  static AiClient of(AiProvider p, String key, {http.Client? client}) => switch (p) {
    AiProvider.claude => ClaudeClient(key, client: client),
    AiProvider.chatgpt => OpenAiClient(key, client: client),
    AiProvider.gemini => GeminiClient(key, client: client),
    AiProvider.copilot => throw AiError('HW Copilot works through your Microsoft 365 account, not a key.'),
  };

  /// Models this key can use, best first where the provider says.
  Future<List<String>> models();

  /// The next reply. [docs] go with the first message.
  Future<String> reply({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  });

  static const timeout = Duration(minutes: 5);

  Future<Map<String, dynamic>> _send(http.BaseRequest Function() make) async {
    final http.Response r;
    try {
      r = await http.Response.fromStream(await http_.send(make()).timeout(timeout));
    } on Exception catch (e) {
      throw AiError('Couldn\'t reach the AI. Check your connection. ($e)');
    }
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw AiError('Your API key was refused. Check it in the study helper settings.');
    }
    if (r.statusCode == 429) {
      throw AiError('Your account hit its usage limit or is out of credit. ${_message(body)}'.trim());
    }
    if (r.statusCode != 200 || body == null) {
      throw AiError('The AI returned an error (${r.statusCode}). ${_message(body)}'.trim());
    }
    return body;
  }

  static String _message(Map<String, dynamic>? body) {
    final e = body?['error'];
    if (e is Map && e['message'] is String) return e['message'] as String;
    if (e is String) return e;
    return '';
  }

  http.Request _json(String method, String url, Map<String, String> headers, [Object? body]) =>
      http.Request(method, Uri.parse(url))
        ..headers.addAll({...headers, if (body != null) 'content-type': 'application/json'})
        ..body = body == null ? '' : jsonEncode(body);
}

/// Anthropic's Messages API.
class ClaudeClient extends AiClient {
  ClaudeClient(super.key, {super.client});

  static const defaultModel = 'claude-opus-5-5';
  static const _base = 'https://api.anthropic.com/v1';

  Map<String, String> get _headers => {
    'x-api-key': key,
    'anthropic-version': '2026-10-21',
    // When a request is declined by a safety check, retry on a model
    // Anthropic picks instead of failing.
    'anthropic-beta': 'server-side-fallback-2026-07-01',
  };

  @override
  Future<List<String>> models() async {
    final j = await _send(() => _json('GET', '$_base/models?limit=100', _headers));
    final ids = [for (final m in (j['data'] as List? ?? const [])) (m as Map)['id'] as String];
    // Keep the default first when the key can use it.
    return [if (ids.contains(defaultModel)) defaultModel, ...ids.where((m) => m != defaultModel)];
  }

  static Map<String, dynamic> body({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) => {
    'model': model,
    'max_tokens': 16000,
    'system': system,
    'output_config': {'effort': 'medium'},
    'fallbacks': 'default',
    // Cache the materials so each follow-up question costs much less.
    'cache_control': {'type': 'ephemeral'},
    'messages': [
      for (var i = 0; i < turns.length; i++)
        {
          'role': turns[i].fromUser ? 'user' : 'assistant',
          'content': [
            if (i == 0)
              for (final d in docs)
                d.isPdf
                    ? {
                        'type': 'document',
                        'source': {'type': 'base64', 'media_type': 'application/pdf', 'data': base64Encode(d.bytes!)},
                        'title': d.name,
                      }
                    : {
                        'type': 'document',
                        'source': {'type': 'text', 'media_type': 'text/plain', 'data': d.text},
                        'title': d.name,
                      },
            {'type': 'text', 'text': turns[i].text},
          ],
        },
    ],
  };

  @override
  Future<String> reply({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) async {
    final j = await _send(
      () => _json('POST', '$_base/messages', _headers, body(model: model, system: system, turns: turns, docs: docs)),
    );
    return parse(j);
  }

  static String parse(Map<String, dynamic> j) {
    if (j['stop_reason'] == 'refusal') {
      throw AiError('Claude declined to answer that. Try asking in a different way.');
    }
    final text = [
      for (final b in (j['content'] as List? ?? const []))
        if ((b as Map)['type'] == 'text') b['text'] as String,
    ].join('\n\n').trim();
    if (text.isEmpty) throw AiError('Claude sent an empty reply. Try again.');
    if (j['stop_reason'] == 'max_tokens') return '$text\n\n(Reply cut short. Ask me to continue.)';
    return text;
  }
}

/// OpenAI's Responses API.
class OpenAiClient extends AiClient {
  OpenAiClient(super.key, {super.client});

  static const _base = 'https://api.openai.com/v1';

  Map<String, String> get _headers => {'authorization': 'Bearer $key'};

  @override
  Future<List<String>> models() async {
    final j = await _send(() => _json('GET', '$_base/models', _headers));
    final ids = [for (final m in (j['data'] as List? ?? const [])) (m as Map)['id'] as String];
    // Chat models only: leave out embeddings, audio, images and moderation.
    final chat = ids
        .where((id) => RegExp(r'^(gpt|o\d|chatgpt)').hasMatch(id))
        .where((id) => !RegExp(r'audio|realtime|tts|transcribe|image|search|embedding|instruct').hasMatch(id))
        .toList();
    chat.sort((a, b) => b.compareTo(a)); // Newer versions sort later by name.
    return chat;
  }

  static Map<String, dynamic> body({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) => {
    'model': model,
    'instructions': system,
    'store': false,
    'input': [
      for (var i = 0; i < turns.length; i++)
        turns[i].fromUser
            ? {
                'role': 'user',
                'content': [
                  if (i == 0)
                    for (final d in docs)
                      d.isPdf
                          ? {
                              'type': 'input_file',
                              'filename': d.name,
                              'file_data': 'data:application/pdf;base64,${base64Encode(d.bytes!)}',
                            }
                          : {'type': 'input_text', 'text': '<document name="${d.name}">\n${d.text}\n</document>'},
                  {'type': 'input_text', 'text': turns[i].text},
                ],
              }
            : {'role': 'assistant', 'content': turns[i].text},
    ],
  };

  @override
  Future<String> reply({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) async {
    final j = await _send(
      () => _json('POST', '$_base/responses', _headers, body(model: model, system: system, turns: turns, docs: docs)),
    );
    return parse(j);
  }

  static String parse(Map<String, dynamic> j) {
    final parts = <String>[];
    for (final o in (j['output'] as List? ?? const [])) {
      if ((o as Map)['type'] != 'message') continue;
      for (final c in (o['content'] as List? ?? const [])) {
        if ((c as Map)['type'] == 'output_text') parts.add(c['text'] as String);
        if (c['type'] == 'refusal') throw AiError('ChatGPT declined to answer that. Try asking in a different way.');
      }
    }
    final text = parts.join('\n\n').trim();
    if (text.isEmpty) throw AiError('ChatGPT sent an empty reply. Try again.');
    return text;
  }
}

/// Google's Gemini API.
class GeminiClient extends AiClient {
  GeminiClient(super.key, {super.client});

  static const _base = 'https://generativelanguage.googleapis.com/v1beta';

  Map<String, String> get _headers => {'x-goog-api-key': key};

  @override
  Future<List<String>> models() async {
    final j = await _send(() => _json('GET', '$_base/models?pageSize=200', _headers));
    final list = [
      for (final m in (j['models'] as List? ?? const []))
        if (((m as Map)['supportedGenerationMethods'] as List? ?? const []).contains('generateContent') &&
            (m['name'] as String).startsWith('models/gemini'))
          (m['name'] as String).substring('models/'.length),
    ];
    list.sort((a, b) => b.compareTo(a));
    return list;
  }

  static Map<String, dynamic> body({
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) => {
    'systemInstruction': {
      'parts': [
        {'text': system},
      ],
    },
    'contents': [
      for (var i = 0; i < turns.length; i++)
        {
          'role': turns[i].fromUser ? 'user' : 'model',
          'parts': [
            if (i == 0)
              for (final d in docs)
                d.isPdf
                    ? {
                        'inlineData': {'mimeType': 'application/pdf', 'data': base64Encode(d.bytes!)},
                      }
                    : {'text': '<document name="${d.name}">\n${d.text}\n</document>'},
            {'text': turns[i].text},
          ],
        },
    ],
  };

  @override
  Future<String> reply({
    required String model,
    required String system,
    required List<ChatTurn> turns,
    required List<StudyDoc> docs,
  }) async {
    final j = await _send(
      () => _json(
        'POST',
        '$_base/models/${Uri.encodeComponent(model)}:generateContent',
        _headers,
        body(system: system, turns: turns, docs: docs),
      ),
    );
    return parse(j);
  }

  static String parse(Map<String, dynamic> j) {
    final cands = j['candidates'] as List? ?? const [];
    if (cands.isEmpty) {
      final reason = (j['promptFeedback'] as Map?)?['blockReason'];
      throw AiError(reason != null ? 'Gemini declined to answer that ($reason).' : 'Gemini sent an empty reply.');
    }
    final c = cands.first as Map;
    final text = [
      for (final p in ((c['content'] as Map?)?['parts'] as List? ?? const []))
        if ((p as Map)['text'] is String && p['thought'] != true) p['text'] as String,
    ].join('\n\n').trim();
    if (text.isEmpty) {
      throw AiError(
        c['finishReason'] == 'SAFETY' ? 'Gemini declined to answer that.' : 'Gemini sent an empty reply. Try again.',
      );
    }
    return text;
  }
}

/// Limits on what a single request may carry, under each provider's own.
const maxStudyBytes = 20 * 1024 * 1024;

const studySystemPrompt =
    'You are a patient, encouraging study partner for a university student preparing for an exam. '
    'Work from the course materials provided. Be accurate; if the materials don\'t cover something, say so '
    'rather than guessing. Use clear explanations, worked examples, and exam-style practice questions. '
    'When you quiz the student, ask one question at a time and wait for their answer. '
    'Keep replies focused and easy to read on a small screen.';

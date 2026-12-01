import 'dart:convert';

import 'package:cricket_scorer/cloud/app_check_admin.dart';
import 'package:flutter_test/flutter_test.dart';

const code = '1A2B3C4D-1234-4ABC-89AB-123456789ABC';

/// Plays Google's App Check API: replies from [replies] in order, and
/// records each request.
class FakeApi {
  FakeApi(this.replies);
  final List<({int status, String body})> replies;
  final calls =
      <({String method, Uri url, Map<String, String> h, String? body})>[];
  var tokens = 0;

  Future<({int status, String body})> send(
    String method,
    Uri url,
    Map<String, String> h,
    String? body,
  ) async {
    calls.add((method: method, url: url, h: h, body: body));
    return replies.removeAt(0);
  }

  AppCheckAdmin admin() => AppCheckAdmin(
    appId: '1:99:android:ab',
    projectNumber: '99',
    projectId: 'demo',
    accessToken: ({bool retry = false}) async => 'tok${tokens++}',
    send: send,
  );
}

({int status, String body}) ok([Object body = const {}]) =>
    (status: 200, body: jsonEncode(body));

({int status, String body}) err(int status, String message) => (
  status: status,
  body: jsonEncode({
    'error': {'message': message},
  }),
);

void main() {
  test('approving a phone registers its code under the app', () async {
    final api = FakeApi([ok()]);
    await api.admin().add('Ravi\'s phone', code.toLowerCase());
    final c = api.calls.single;
    expect(c.method, 'POST');
    expect(
      c.url.toString(),
      'https://firebaseappcheck.googleapis.com/v1/projects/99/apps/'
      '1:99:android:ab/debugTokens',
    );
    expect(c.h['Authorization'], 'Bearer tok0');
    expect(c.h['x-goog-user-project'], 'demo');
    expect(jsonDecode(c.body!), {
      'displayName': 'Ravi\'s phone',
      'token': code,
    });
  });

  test('lists every page of approved phones, sorted', () async {
    final api = FakeApi([
      ok({
        'debugTokens': [
          {'name': 'projects/99/apps/a/debugTokens/2', 'displayName': 'Zed'},
        ],
        'nextPageToken': 'p2',
      }),
      ok({
        'debugTokens': [
          {'name': 'projects/99/apps/a/debugTokens/1', 'displayName': 'Ann'},
        ],
      }),
    ]);
    final phones = await api.admin().list();
    expect(phones.map((p) => p.label), ['Ann', 'Zed']);
    expect(api.calls[1].url.queryParameters['pageToken'], 'p2');
  });

  test('removes by name, and only this app\'s tokens', () async {
    final api = FakeApi([ok()]);
    const p = ApprovedPhone('projects/99/apps/a/debugTokens/7', 'Old', null);
    await api.admin().remove(p);
    expect(api.calls.single.method, 'DELETE');
    expect(api.calls.single.url.path, '/v1/projects/99/apps/a/debugTokens/7');
    expect(
      () => api.admin().remove(const ApprovedPhone('evil', 'x', null)),
      throwsA(isA<AppCheckAdminError>()),
    );
  });

  test('an expired token is refreshed once', () async {
    final api = FakeApi([(status: 401, body: ''), ok()]);
    await api.admin().add('A', code);
    expect(api.calls.map((c) => c.h['Authorization']), [
      'Bearer tok0',
      'Bearer tok1',
    ]);
  });

  test('a code that is not a code is refused before calling Google', () {
    final api = FakeApi([]);
    expect(
      () => api.admin().add('A', 'hello'),
      throwsA(isA<AppCheckAdminError>()),
    );
    expect(api.calls, isEmpty);
    expect(AppCheckAdmin.validCode(code), isTrue);
  });

  test('Google\'s refusals become plain words', () async {
    Future<String> message(({int status, String body}) reply) async {
      try {
        await FakeApi([reply]).admin().add('A', code);
        return '';
      } on AppCheckAdminError catch (e) {
        return e.message;
      }
    }

    expect(
      await message(err(409, 'Token already exists')),
      'That phone is already approved.',
    );
    expect(await message(err(403, 'denied')), contains('owner'));
    expect(await message(err(404, 'not found')), contains('register'));
    expect(
      await message(err(403, 'API has not been used in project')),
      contains('switched on'),
    );
  });
}

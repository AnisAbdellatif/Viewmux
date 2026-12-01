import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/dev/control_host.dart';

void main() {
  late ProviderContainer container;
  late ControlServer server;
  final client = HttpClient();

  setUp(() async {
    container = ProviderContainer();
    server = ControlServer(container, auth: 'secret-for-test');
    await server.start(0);
  });

  tearDown(() async {
    await server.stop();
    container.dispose();
  });

  Future<(int, Map<String, Object?>)> call(
    String method,
    String path, {
    String? auth,
    Object? body,
  }) async {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    if (auth != null) req.headers.set('authorization', 'Bearer $auth');
    if (body != null) req.write(jsonEncode(body));
    final res = await req.close();
    final text = await utf8.decoder.bind(res).join();
    return (res.statusCode, jsonDecode(text) as Map<String, Object?>);
  }

  test('refuses a request without the bearer value', () async {
    expect((await call('GET', '/resources')).$1, 401);
    expect((await call('GET', '/resources', auth: 'wrong')).$1, 401);
  });

  test('unknown endpoint and bad input are client errors', () async {
    expect((await call('GET', '/nope', auth: 'secret-for-test')).$1, 404);
    final bad = await call(
      'POST',
      '/open',
      auth: 'secret-for-test',
      body: {'url': 'not a link'},
    );
    expect(bad.$1, 400);
  });

  test('tabs can be opened and listed', () async {
    final r = await call('POST', '/tab/new', auth: 'secret-for-test');
    expect(r.$1, 200);
    expect((r.$2['tabs']! as List).length, 2);
  });
}

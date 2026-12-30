import 'dart:async';
import 'dart:convert';

import 'package:financas_pessoais/main.dart';
import 'package:financas_pessoais/screens/auth_screen.dart';
import 'package:financas_pessoais/screens/change_password_screen.dart';
import 'package:financas_pessoais/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Entrar, sair e recuperar a senha, com um Supabase simulado.
void main() {
  testWidgets('login, logout e recuperação de senha trocam de tela', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final user = {'id': 'u1', 'aud': 'authenticated', 'email': 'teste@example.com',
      'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-01-01T00:00:00Z'};
    final session = jsonEncode({
      'access_token': '${b64({'alg': 'none'})}.${b64({'sub': 'u1', 'exp': exp})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 86400, 'expires_at': exp, 'user': user,
    });
    final calls = <String, String>{};
    // Sem grupo, a tela inicial abre um diálogo por cima.
    const day = '2026-01-01T00:00:00Z';
    final members = jsonEncode([
      {'id': 'm1', 'group_id': 'g1', 'user_id': 'u1', 'role': 'admin', 'status': 'active',
        'created_at': day, 'updated_at': day,
        'groups': {'id': 'g1', 'name': 'Casa', 'created_by': 'u1', 'created_at': day, 'updated_at': day}},
    ]);

    await tester.runAsync(() => Supabase.initialize(
          url: 'http://localhost',
          anonKey: 'teste',
          httpClient: MockClient((request) async {
            final name = request.url.pathSegments.last;
            calls['${request.method} $name'] = request.body;
            http.Response json(String body, [int status = 200]) => http.Response(body, status,
                request: request, headers: {'content-type': 'application/json; charset=utf-8'});
            if (name == 'token') {
              return request.body.contains('senha-certa')
                  ? json(session)
                  : json('{"code":"invalid_credentials","error_code":"invalid_credentials","msg":"Invalid login credentials"}', 400);
            }
            if (name == 'user') return json(jsonEncode(user));
            if (name == 'recover') return json('{}');
            if (name == 'logout') return http.Response('', 204, request: request);
            if (name == 'group_members') return json(members);
            return json(name == 'get_unread_notifications_count' ? '0' : '[]');
          }),
          authOptions: const FlutterAuthClientOptions(
              localStorage: EmptyLocalStorage(), autoRefreshToken: false, detectSessionInUri: false),
        ));

    // As fontes não são baixadas em teste; qualquer outro erro continua valendo.
    Future<void> step(FutureOr<void> Function() body) {
      final done = Completer<void>();
      runZonedGuarded(() async {
        await body();
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        done.complete();
      }, (e, st) {
        if ('$e'.contains('GoogleFonts')) return;
        if (!done.isCompleted) done.completeError(e, st);
      });
      return done.future;
    }

    final auth = Supabase.instance.client.auth;
    final fields = find.byType(TextFormField);

    await step(() => tester.pumpWidget(const MyApp()));
    expect(find.byType(AuthScreen), findsOneWidget);

    await step(() async {
      await tester.enterText(fields.at(0), 'teste@example.com');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Esqueci minha senha'));
    });
    expect(calls['POST recover'], contains('teste@example.com'));
    expect(find.textContaining('você receberá um link'), findsOneWidget);

    await step(() async {
      await tester.enterText(fields.at(1), 'senha-errada');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Entrar'));
    });
    expect(find.text('E-mail ou senha incorretos.'), findsOneWidget);

    await step(() async {
      await tester.enterText(fields.at(1), 'senha-certa');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Entrar'));
    });
    expect(find.byType(HomeScreen), findsOneWidget);

    await step(() async => unawaited(auth.signOut()));
    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    // Chegada pelo link do e-mail.
    await step(() async {
      unawaited(auth.recoverSession(session));
      // ignore: invalid_use_of_internal_member
      auth.notifyAllSubscribers(AuthChangeEvent.passwordRecovery);
    });
    expect(find.byType(ChangePasswordScreen), findsOneWidget);
    expect(find.text('Senha atual'), findsNothing);

    await step(() async {
      await tester.enterText(fields.at(0), 'senha-nova-1');
      await tester.enterText(fields.at(1), 'outra-coisa');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Salvar nova senha'));
    });
    expect(find.text('As senhas não são iguais'), findsOneWidget);
    expect(calls.containsKey('PUT user'), isFalse);

    await step(() async {
      await tester.enterText(fields.at(1), 'senha-nova-1');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Salvar nova senha'));
    });
    expect(calls['PUT user'], contains('senha-nova-1'));
    expect(find.byType(HomeScreen), findsOneWidget);

    // Encerra animações e a reconexão do Realtime.
    await tester.pumpWidget(const SizedBox());
    final realtime = Supabase.instance.client.realtime;
    unawaited(realtime.removeAllChannels());
    await tester.pump(const Duration(seconds: 30));
    realtime.reconnectTimer.reset();
    await tester.pump(const Duration(seconds: 1));
  });
}

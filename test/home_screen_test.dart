import 'dart:async';
import 'dart:convert';

import 'package:financas_pessoais/main.dart';
import 'package:financas_pessoais/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Abre o app logado, com um Supabase simulado: pega falha de inicialização e de
// conversão dos dados sem tocar no banco real.
void main() {
  testWidgets('tela inicial carrega o grupo e mostra os valores', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    final now = DateTime.now();
    final day = DateTime(now.year, now.month, 10).toIso8601String();
    final group = {'id': 'g1', 'name': 'Casa', 'created_by': 'u1', 'created_at': day, 'updated_at': day};
    final tables = <String, dynamic>{
      'groups': [group],
      'group_members': [
        {'id': 'm1', 'group_id': 'g1', 'user_id': 'u1', 'role': 'admin', 'status': 'active',
          'created_at': day, 'updated_at': day, 'groups': group},
      ],
      'expense': [
        {'id': 1, 'type': 'ENTRADA', 'amount': '3000', 'description': 'Salário', 'category': 'Salário',
          'date': day, 'isPago': true, 'userId': 'u1', 'group_id': 'g1', 'created_at': day},
        {'id': 2, 'type': 'DESPESA', 'amount': '1200.50', 'description': 'Aluguel', 'category': 'Moradia',
          'date': day, 'isPago': false, 'userId': 'u1', 'group_id': 'g1', 'created_at': day},
      ],
      'credit_card_transactions': [
        {'id': 't1', 'credit_card_id': 'c1', 'description': 'Loja', 'amount': 77.7,
          'transaction_date': day, 'reference_month': now.month, 'reference_year': now.year,
          'is_payment': false, 'group_id': 'g1'},
      ],
    };

    String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final exp = now.add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final session = jsonEncode({
      'access_token': '${b64({'alg': 'none'})}.${b64({'sub': 'u1', 'exp': exp})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 86400, 'expires_at': exp,
      'user': {'id': 'u1', 'aud': 'authenticated', 'email': 'teste@example.com',
        'app_metadata': {}, 'user_metadata': {}, 'created_at': day},
    });

    await tester.runAsync(() async {
      await Supabase.initialize(
        url: 'http://localhost',
        anonKey: 'teste',
        httpClient: MockClient((request) async {
          final name = request.url.pathSegments.last;
          if (name == 'token') return http.Response(session, 200, request: request);
          final body = name == 'get_unread_notifications_count' ? 0 : tables[name] ?? [];
          return http.Response(jsonEncode(body), 200,
              request: request, headers: {'content-type': 'application/json; charset=utf-8'});
        }),
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), autoRefreshToken: false, detectSessionInUri: false),
      );
      await Supabase.instance.client.auth.recoverSession(session);
    });

    // As fontes não são baixadas em teste; qualquer outro erro continua valendo.
    Future<void> ignoringFonts(Future<void> Function() body) {
      final done = Completer<void>();
      runZonedGuarded(() async {
        await body();
        done.complete();
      }, (e, st) {
        if ('$e'.contains('GoogleFonts')) return;
        if (!done.isCompleted) done.completeError(e, st);
      });
      return done.future;
    }

    await ignoringFonts(() async {
      await tester.pumpWidget(const MyApp());
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.textContaining('Aluguel'), findsWidgets);
    expect(find.textContaining('1.799,50'), findsOneWidget);
    expect(find.textContaining('77,70'), findsOneWidget);

    await ignoringFonts(() async {
      await tester.tap(find.text('Dicas Financeiras'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    });
    expect(find.textContaining('saldo positivo'), findsOneWidget);

    // Encerra animações e a reconexão do Realtime.
    await tester.pumpWidget(const SizedBox());
    final realtime = Supabase.instance.client.realtime;
    unawaited(realtime.removeAllChannels());
    await tester.pump(const Duration(seconds: 30));
    realtime.reconnectTimer.reset();
    await tester.pump(const Duration(seconds: 1));
  });
}

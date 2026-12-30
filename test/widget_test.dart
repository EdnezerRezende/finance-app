import 'dart:convert';
import 'dart:typed_data';

import 'package:financas_pessoais/models/credit_card_master.dart';
import 'package:financas_pessoais/models/finance.dart';
import 'package:financas_pessoais/models/transaction.dart';
import 'package:financas_pessoais/providers/credit_card_transaction_provider.dart';
import 'package:financas_pessoais/services/bank_integration_service.dart';
import 'package:flutter_test/flutter_test.dart';

final card = CreditCardMaster.fromSupabase({'id': 'c1', 'name': 'Cartão', 'bank_name': 'Itaú'});

void main() {
  test('valor em texto do banco vira número e volta igual', () {
    final t = Transaction.fromSupabase({
      'id': 1, 'type': 'DESPESA', 'amount': '1234.5', 'description': 'Mercado',
      'date': '2026-02-28T00:00:00+00:00', 'isPago': true, 'userId': 'u', 'group_id': 'g',
    });
    expect(t.amount, 1234.5);
    expect(t.isExpense, isTrue);
    expect(t.toSupabase()['amount'], 1234.5);

    final f = Finance.fromSupabase({
      'id': 1, 'created_at': '2026-01-01T00:00:00Z', 'tipo': 'Consórcio', 'valorTotal': '100.5',
    });
    expect(f.valorTotal, 100.5);
    expect(f.valorPago, isNull);
  });

  test('valores nos formatos dos bancos', () {
    const cases = {
      '1234.56': 1234.56, '1.234,56': 1234.56, '1,234.56': 1234.56,
      r'R$ 1.234,56': 1234.56, r'-R$ 50,00': -50.0, '12,5': 12.5, '1.234': 1234.0,
      '1.234.567': 1234567.0,
    };
    cases.forEach((text, value) => expect(BankIntegrationService.parseAmount(text), value, reason: text));
    expect(BankIntegrationService.parseAmount('abc'), isNull);
  });

  test('CSV brasileiro com acento e reimportação sem duplicar', () async {
    const csv = 'data;lançamento;valor\r\n10/02/2026;Açougue;1.234,56\r\n'
        '11/02/2026;Café;5,00\r\n11/02/2026;Café;5,00\r\n';
    for (final bytes in [utf8.encode(csv), latin1.encode(csv)]) {
      final rows = await BankIntegrationService.importFromCSV(Uint8List.fromList(bytes), card, 'u');
      expect(rows.map((t) => t.description), ['Açougue', 'Café', 'Café']);
      expect(rows.first.amount, 1234.56);
      expect(rows.first.transactionDate, DateTime(2026, 2, 10));
      expect(CreditCardTransactionProvider.withoutDuplicates(rows, rows), isEmpty);
      expect(CreditCardTransactionProvider.withoutDuplicates(rows, rows.take(2).toList()), hasLength(1));
    }
  });

  test('CSV do Nubank e linha inválida recusada', () async {
    Future<int> run(String s) async => (await BankIntegrationService.importFromCSV(
        Uint8List.fromList(utf8.encode(s)), card, 'u')).length;
    expect(await run('date,title,amount\n2026-02-10,"Loja, Centro",10.50\n'), 1);
    expect(run('date,title,amount\n2026-02-10,Loja,10.50\n2026-02-11,Loja,xx\n'), throwsException);
  });
}

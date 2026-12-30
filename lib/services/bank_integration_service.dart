import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import '../models/credit_card_master.dart';
import '../models/credit_card_transaction.dart';

/// Importa faturas em CSV com as colunas data, descrição e valor, nessa ordem.
class BankIntegrationService {
  static Future<List<CreditCardTransaction>> importFromCSV(
    Uint8List fileBytes,
    CreditCardMaster targetCard,
    String userId, {
    int? referenceMonth,
    int? referenceYear,
  }) async {
    final lines = const LineSplitter()
        .convert(_decode(fileBytes))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.isEmpty) throw Exception('CSV vazio');

    final delimiter = ';'.allMatches(lines.first).length >= 2 ? ';' : ',';
    final parser = CsvToListConverter(
      fieldDelimiter: delimiter, eol: '\n', shouldParseNumbers: false);

    final transactions = <CreditCardTransaction>[];
    final badLines = <int>[];
    for (var i = 0; i < lines.length; i++) {
      final row = parser.convert(lines[i]).first.map((c) => '$c'.trim()).toList();
      final date = row.length < 3 ? null : _parseDate(row[0]);
      final amount = row.length < 3 ? null : parseAmount(row[2]);
      if (date == null || amount == null) {
        if (i > 0) badLines.add(i + 1); // a primeira linha é o cabeçalho
        continue;
      }
      // Valores negativos são pagamentos/créditos, positivos são gastos
      final isPayment = amount < 0;
      transactions.add(CreditCardTransaction(
        id: '',
        creditCardId: targetCard.id,
        description: '${isPayment ? 'PAGAMENTO: ' : ''}${row[1]}',
        amount: amount,
        transactionDate: date,
        referenceMonth: referenceMonth ?? date.month,
        referenceYear: referenceYear ?? date.year,
        isPayment: isPayment,
      ));
    }

    // Importar pela metade esconderia gastos: melhor recusar e dizer onde está o problema.
    if (badLines.isNotEmpty) {
      throw Exception('Não entendi as linhas ${badLines.take(5).join(', ')}. '
          'O arquivo precisa ter data, descrição e valor, nessa ordem. Nada foi importado');
    }
    if (transactions.isEmpty) throw Exception('Nenhuma transação encontrada no arquivo');
    return transactions;
  }

  static String _decode(Uint8List bytes) {
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes); // bancos que exportam em ANSI
    }
    return text.replaceFirst('\uFEFF', '');
  }

  static DateTime? _parseDate(String text) {
    final br = RegExp(r'^(\d{2})/(\d{2})/(\d{4})').firstMatch(text);
    return DateTime.tryParse(br == null ? text : '${br[3]}-${br[2]}-${br[1]}');
  }

  /// Aceita 1234.56, 1.234,56, 1,234.56 e R$ 1.234,56.
  static double? parseAmount(String text) {
    var t = text.replaceAll(RegExp(r'[R$\s\u00A0]'), '');
    if (t.lastIndexOf(',') > t.lastIndexOf('.')) {
      t = t.replaceAll('.', '').replaceAll(',', '.');
    } else if (t.contains(',') || RegExp(r'^-?\d{1,3}(\.\d{3})+$').hasMatch(t)) {
      t = t.contains(',') ? t.replaceAll(',', '') : t.replaceAll('.', '');
    }
    return double.tryParse(t);
  }
}

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../models/transaction.dart';
import '../services/supabase_service.dart';

class TransactionProvider with ChangeNotifier {
  List<Transaction> _transactions = [];
  bool _isLoading = false;
  String? _error;
  String? _currentGroupId;
  RealtimeChannel? _realtimeChannel;
  DateTime? _lastLoadedMonth;

  List<Transaction> get transactions => _transactions;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? get currentGroupId => _currentGroupId;

  void setCurrentGroup(String? groupId) {
    if (_currentGroupId != groupId) {
      _currentGroupId = groupId;
      _transactions.clear();
      
      _subscribeRealtime();
      notifyListeners();
    }
  }

  void _subscribeRealtime() {
    _realtimeChannel?.unsubscribe();
    if (_currentGroupId == null) return;

    final supabase = Supabase.instance.client;
    _realtimeChannel = supabase
        .channel('expense_realtime_$_currentGroupId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'expense',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'group_id',
            value: _currentGroupId!,
          ),
          callback: (payload) => _onRealtimeInsert(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'expense',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'group_id',
            value: _currentGroupId!,
          ),
          callback: (payload) => _onRealtimeUpdate(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'expense',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'group_id',
            value: _currentGroupId!,
          ),
          callback: (payload) => _onRealtimeDelete(payload.oldRecord),
        )
        .subscribe();
  }

  void _onRealtimeInsert(Map<String, dynamic> record) {
    if (record.isEmpty) return;

    final exists = _transactions.any((t) => t.id == record['id']);
    if (exists) return;

    final newTransaction = Transaction.fromSupabase(record);

    if (_lastLoadedMonth != null &&
        (newTransaction.date.year != _lastLoadedMonth!.year ||
         newTransaction.date.month != _lastLoadedMonth!.month)) {
      return;
    }

    _transactions.add(newTransaction);
    _transactions.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
  }

  void _onRealtimeUpdate(Map<String, dynamic> record) {
    if (record.isEmpty) return;

    final index = _transactions.indexWhere((t) => t.id == record['id']);
    if (index == -1) return;

    final updated = Transaction.fromSupabase(record);

    _transactions[index] = updated;
    _transactions.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
  }

  void _onRealtimeDelete(Map<String, dynamic> record) {
    if (record.isEmpty) return;
    _transactions.removeWhere((t) => t.id == record['id']);
    notifyListeners();
  }

  void disposeRealtime() {
    _realtimeChannel?.unsubscribe();
    _realtimeChannel = null;
  }
  
  List<Transaction> getExpensesByMonth(DateTime selectedMonth) {
    return _transactions.where((t) => 
      t.type == "DESPESA" && 
      t.date.year == selectedMonth.year && 
      t.date.month == selectedMonth.month
    ).toList();
  }
  
  List<Transaction> getIncomesByMonth(DateTime selectedMonth) {
    return _transactions.where((t) => 
      t.type == "ENTRADA" && 
      t.date.year == selectedMonth.year && 
      t.date.month == selectedMonth.month
    ).toList();
  }

  // Legacy getters for backward compatibility - now use current month
  List<Transaction> get expenses {
    final currentMonth = DateTime.now();
    return getExpensesByMonth(currentMonth);
  }
  
  List<Transaction> get incomes {
    final currentMonth = DateTime.now();
    return getIncomesByMonth(currentMonth);
  }

  double get totalExpenses => expenses.fold(0, (sum, t) => sum + t.amount);
  double get totalIncomes => incomes.fold(0, (sum, t) => sum + t.amount);
  double get balance => totalIncomes - totalExpenses;

  List<Transaction> getTransactionsByMonth(DateTime month) {
    return _transactions.where((t) {
      return t.date.year == month.year && t.date.month == month.month;
    }).toList();
  }

  List<Transaction> getTransactionsByCategory(String categoryId) {
    return _transactions.where((t) => t.categoryId == categoryId).toList();
  }

  List<Transaction> getTransactionsByCategoryName(String categoryName) {
    return _transactions.where((t) => t.categoryName == categoryName).toList();
  }

  Future<void> loadTransactions({DateTime? month}) async {
    if (!SupabaseService.isLoggedIn) {
      _error = 'Usuário não autenticado';
      notifyListeners();
      return;
    }

    if (_currentGroupId == null) {
      _error = 'Nenhum grupo selecionado';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _lastLoadedMonth = month;
      final data = await SupabaseService.getExpenses(month: month, groupId: _currentGroupId);
      
      _transactions = data.map((json) => Transaction.fromSupabase(json)).toList();
      
      _transactions.sort((a, b) => b.date.compareTo(a.date));
    } catch (e) {
      _error = 'Erro ao carregar transações: $e';
      debugPrint('Error loading transactions: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Load current month transactions
  Future<void> loadCurrentMonthTransactions() async {
    await loadTransactions(month: DateTime.now());
  }

  // Load transactions by date range
  Future<void> loadTransactionsByDateRange(DateTime startDate, DateTime endDate) async {
    if (!SupabaseService.isLoggedIn) {
      _error = 'Usuário não autenticado';
      notifyListeners();
      return;
    }

    if (_currentGroupId == null) {
      _error = 'Nenhum grupo selecionado';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final data = await SupabaseService.getExpensesByDateRange(startDate, endDate, groupId: _currentGroupId);
      
      _transactions = data.map((json) => Transaction.fromSupabase(json)).toList();
      
      _transactions.sort((a, b) => b.date.compareTo(a.date));
    } catch (e) {
      _error = 'Erro ao carregar transações: $e';
      debugPrint('Error loading transactions: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addTransaction(Transaction transaction) async {
    if (!SupabaseService.isLoggedIn) {
      _error = 'Usuário não autenticado';
      notifyListeners();
      return;
    }

    if (_currentGroupId == null) {
      _error = 'Nenhum grupo selecionado';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      // Create new transaction with group ID
      final newTransaction = Transaction(
        id: 0, // Auto-generated by database
        type: transaction.type,
        amount: transaction.amount,
        description: transaction.description,
        category: transaction.category,
        date: transaction.date,
        isPago: transaction.isPago,
        userId: transaction.userId,
        groupId: _currentGroupId,
      );

      final data = await SupabaseService.insertExpense(newTransaction.toSupabase());
      final savedTransaction = Transaction.fromSupabase(data);
      // O realtime pode ter entregue o registro antes.
      _transactions.removeWhere((t) => t.id == savedTransaction.id);
      _transactions.add(savedTransaction);
      _transactions.sort((a, b) => b.date.compareTo(a.date));
    } catch (e) {
      _error = 'Erro ao adicionar transação: $e';
      debugPrint('Error adding transaction: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateTransaction(Transaction transaction) async {
    if (!SupabaseService.isLoggedIn) {
      _error = 'Usuário não autenticado';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await SupabaseService.updateExpense(transaction.id, transaction.toSupabase());
      
      final index = _transactions.indexWhere((t) => t.id == transaction.id);
      if (index != -1) {
        _transactions[index] = transaction;
        _transactions.sort((a, b) => b.date.compareTo(a.date));
      }
    } catch (e) {
      _error = 'Erro ao atualizar transação: $e';
      debugPrint('Error updating transaction: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> deleteTransaction(int id) async {
    if (!SupabaseService.isLoggedIn) {
      _error = 'Usuário não autenticado';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await SupabaseService.deleteExpense(id);
      _transactions.removeWhere((t) => t.id == id);
    } catch (e) {
      _error = 'Erro ao deletar transação: $e';
      debugPrint('Error deleting transaction: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> togglePaymentStatus(int transactionId) async {
    if (!SupabaseService.isLoggedIn) {
      _error = 'Usuário não autenticado';
      notifyListeners();
      return;
    }

    try {
      final transactionIndex = _transactions.indexWhere((t) => t.id == transactionId);
      if (transactionIndex == -1) return;

      final transaction = _transactions[transactionIndex];
      final updatedTransaction = transaction.copyWith(isPago: !transaction.isPago);

      // Update in database
      await SupabaseService.updateExpense(transactionId, {'isPago': updatedTransaction.isPago});
      
      // Update local state
      _transactions[transactionIndex] = updatedTransaction;
      notifyListeners();
    } catch (e) {
      _error = 'Erro ao atualizar status de pagamento: $e';
      debugPrint('Error toggling payment status: $e');
      notifyListeners();
    }
  }

  Map<String, double> getCategoryTotals() {
    final Map<String, double> totals = {};
    
    for (final transaction in _transactions) {
      if (transaction.isExpense) {
        totals[transaction.category] = 
            (totals[transaction.category] ?? 0) + transaction.amount;
      }
    }
    
    return totals;
  }

  Map<String, double> getCategoryTotalsByMonth(DateTime month) {
    final Map<String, double> totals = {};
    final monthTransactions = getTransactionsByMonth(month);
    
    for (final transaction in monthTransactions) {
      if (transaction.type == "DESPESA") {
        totals[transaction.category] = 
            (totals[transaction.category] ?? 0) + transaction.amount;
      }
    }
    
    return totals;
  }

  Map<String, double> getExpensesByCategory() {
    final Map<String, double> totals = {};
    
    for (final transaction in expenses) {
      if (totals.containsKey(transaction.category)) {
        totals[transaction.category] = 
            totals[transaction.category]! + transaction.amount;
      } else {
        totals[transaction.category] = transaction.amount;
      }
    }
    
    return totals;
  }

  Map<String, double> getIncomesByCategory() {
    final Map<String, double> totals = {};
    
    for (final transaction in incomes) {
      if (totals.containsKey(transaction.category)) {
        totals[transaction.category] = 
            totals[transaction.category]! + transaction.amount;
      } else {
        totals[transaction.category] = transaction.amount;
      }
    }
    
    return totals;
  }
} 
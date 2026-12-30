import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthState;
import '../providers/transaction_provider.dart';
import '../providers/credit_card_provider.dart';
import '../providers/credit_card_master_provider.dart';
import '../providers/credit_card_transaction_provider.dart';
import '../providers/ai_provider.dart';
import '../providers/installment_provider.dart';
import '../providers/date_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/group_provider.dart';
import '../providers/notification_provider.dart';
import 'services/supabase_service.dart';
import 'screens/home_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/change_password_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseService.initialize();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => DateProvider()),
        ChangeNotifierProvider(create: (context) => GroupProvider()),
        ChangeNotifierProvider(create: (context) => NotificationProvider()),
        ChangeNotifierProvider(create: (context) => TransactionProvider()),
        ChangeNotifierProvider(create: (context) => CreditCardProvider()),
        ChangeNotifierProvider(create: (context) => CreditCardMasterProvider()),
        ChangeNotifierProvider(create: (context) => CreditCardTransactionProvider()),
        ChangeNotifierProvider(create: (context) => InstallmentProvider()),
        ChangeNotifierProvider(create: (_) => AIProvider()),
        ChangeNotifierProvider(create: (context) => FinanceProvider()),
      ],
      child: MaterialApp(
        title: 'Finanças Pessoais',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          primarySwatch: Colors.blue,
          fontFamily: GoogleFonts.poppins().fontFamily,
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.light,
          ),
          appBarTheme: AppBarTheme(
            elevation: 0,
            centerTitle: true,
            titleTextStyle: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            filled: true,
            fillColor: Colors.grey.shade50,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
        ),
        home: const AuthWrapper(),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isLoading = true;
  bool _isAuthenticated = false;
  bool _recoveringPassword = false;
  bool _linkFailed = false;
  late final StreamSubscription<AuthState> _authSubscription;

  @override
  void initState() {
    super.initState();
    _checkAuthState();
    _listenToAuthChanges();
  }

  @override
  void dispose() {
    _authSubscription.cancel();
    super.dispose();
  }

  void _checkAuthState() async {
    try {
      final hasValidSession = await SupabaseService.hasValidSession();
      if (!mounted) return;
      setState(() {
        _isAuthenticated = hasValidSession;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isAuthenticated = false;
        _isLoading = false;
      });
    }
  }

  void _listenToAuthChanges() {
    _authSubscription = SupabaseService.client.auth.onAuthStateChange.listen((data) {
      setState(() {
        _isAuthenticated = data.session != null;
        if (data.event == AuthChangeEvent.passwordRecovery) {
          _recoveringPassword = true;
        } else if (data.event == AuthChangeEvent.userUpdated || data.session == null) {
          _recoveringPassword = false;
        }
      });
    }, onError: (Object _) {
      // Link do e-mail vencido, já usado ou aberto em outro navegador.
      final link = Uri.base.toString();
      if (link.contains('code=') || link.contains('error_description=')) {
        setState(() => _linkFailed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(
                color: Colors.blue.shade600,
              ),
              const SizedBox(height: 16),
              Text(
                'Carregando...',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!_isAuthenticated) return AuthScreen(linkFailed: _linkFailed);
    return _recoveringPassword ? const ChangePasswordScreen(recovering: true) : const HomeScreen();
  }
} 
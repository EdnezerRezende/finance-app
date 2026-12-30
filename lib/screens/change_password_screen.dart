import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/supabase_service.dart';

/// Define uma nova senha. Quem chega pelo link do e-mail ([recovering]) não
/// informa a senha atual; quem já está no app, sim.
class ChangePasswordScreen extends StatefulWidget {
  final bool recovering;
  const ChangePasswordScreen({super.key, this.recovering = false});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!widget.recovering) {
        await SupabaseService.signIn(
          email: SupabaseService.currentUser!.email!,
          password: _current.text,
        );
      }
      await SupabaseService.client.auth.updateUser(UserAttributes(password: _password.text));
      messenger.showSnackBar(const SnackBar(content: Text('Senha alterada com sucesso.')));
      // Na recuperação, o AuthWrapper troca a tela sozinho.
      if (!widget.recovering) navigator.pop();
    } catch (e) {
      if (mounted) setState(() => _error = SupabaseService.authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String label, TextEditingController controller, String? Function(String) validator) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextFormField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Icons.lock)),
          validator: (value) => validator(value ?? ''),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.recovering ? 'Criar nova senha' : 'Alterar senha'),
        backgroundColor: Colors.blue.shade600,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.recovering)
                    _field('Senha atual', _current, (v) => v.isEmpty ? 'Informe a senha atual' : null),
                  _field('Nova senha', _password,
                      (v) => v.length < 8 ? 'Use pelo menos 8 caracteres' : null),
                  _field('Repita a nova senha', _confirm,
                      (v) => v != _password.text ? 'As senhas não são iguais' : null),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(_error!, style: TextStyle(color: Colors.red.shade700)),
                    ),
                  ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Salvando...' : 'Salvar nova senha'),
                  ),
                  if (widget.recovering)
                    TextButton(
                      onPressed: _saving ? null : SupabaseService.signOut,
                      child: const Text('Cancelar'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

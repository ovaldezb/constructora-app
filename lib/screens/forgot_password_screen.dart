import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../theme/app_colors.dart';

/// Recuperación de contraseña en dos pasos:
/// 1. Se envía un código al email (Cognito ForgotPassword).
/// 2. El usuario captura el código y su nueva contraseña.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final TextEditingController _emailController;
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _codeSent = false;
  bool _isLoading = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail.trim());
  }

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _snack(String msg, {bool error = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : AppColors.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);
    final error = await Provider.of<AuthService>(context, listen: false)
        .forgotPassword(_emailController.text);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (error == null) _codeSent = true;
    });
    if (error != null) {
      _snack(error);
    } else {
      _snack('Te enviamos un código a tu email. Revisa también spam.',
          error: false);
    }
  }

  Future<void> _confirm() async {
    FocusScope.of(context).unfocus();
    final code = _codeController.text.trim();
    final pass = _passwordController.text;
    if (code.isEmpty) return _snack('Ingresa el código que recibiste.');
    if (pass.length < 8) {
      return _snack('La contraseña debe tener al menos 8 caracteres.');
    }
    if (pass != _confirmController.text) {
      return _snack('Las contraseñas no coinciden.');
    }

    setState(() => _isLoading = true);
    final error = await Provider.of<AuthService>(context, listen: false)
        .confirmForgotPassword(_emailController.text, code, pass);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (error != null) return _snack(error);

    TextInput.finishAutofillContext();
    _snack('Contraseña actualizada. Ya puedes iniciar sesión.', error: false);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recuperar contraseña')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _codeSent
                      ? 'Escribe el código que llegó a tu email y elige una nueva contraseña.'
                      : 'Escribe tu email y te enviaremos un código para crear una nueva contraseña.',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _emailController,
                  enabled: !_codeSent,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  autofillHints: const [AutofillHints.username],
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                if (_codeSent) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _codeController,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    decoration: const InputDecoration(
                      labelText: 'Código de verificación',
                      prefixIcon: Icon(Icons.pin_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: InputDecoration(
                      labelText: 'Nueva contraseña',
                      prefixIcon: const Icon(Icons.lock_reset),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _confirmController,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Confirmar contraseña',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mínimo 8 caracteres, con mayúscula, minúscula, número y carácter especial.',
                    style:
                        TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
                const SizedBox(height: 28),
                _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : ElevatedButton(
                        onPressed: _codeSent ? _confirm : _sendCode,
                        child: Text(_codeSent
                            ? 'Cambiar contraseña'
                            : 'Enviar código'),
                      ),
                if (_codeSent)
                  TextButton(
                    onPressed: _isLoading ? null : _sendCode,
                    child: const Text('Reenviar código'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

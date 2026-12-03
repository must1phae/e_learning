import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _loading = false;
  String? _error;

  Future<void> _register() async {
    if (_loading || !_form.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await http
          .post(
            Uri.parse('$apiBaseUrl/api/auth/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'full_name': _name.text.trim(),
              'email': _email.text.trim(),
              'password': _password.text,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;
      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Compte créé. Tu peux te connecter.')),
        );
        Navigator.of(context).pop();
        return;
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final message = data is Map ? data['message'] : null;
      setState(() {
        _error = message is String ? message : 'Inscription impossible.';
      });
    } on FormatException {
      if (mounted) setState(() => _error = 'Réponse du serveur illisible.');
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Inscription non confirmée. Vérifie la connexion.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Créer un compte étudiant')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextFormField(
              controller: _name,
              enabled: !_loading,
              decoration: const InputDecoration(labelText: 'Nom complet'),
              validator: (value) {
                final length = value?.trim().length ?? 0;
                return length == 0 || length > 100
                    ? 'Saisis un nom de 1 à 100 caractères.'
                    : null;
              },
            ),
            TextFormField(
              controller: _email,
              enabled: !_loading,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (value) {
                final email = value?.trim() ?? '';
                if (email.length > 150 ||
                    !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                  return 'Saisis une adresse email valide.';
                }
                return null;
              },
            ),
            TextFormField(
              controller: _password,
              enabled: !_loading,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe'),
              validator: (value) {
                final password = value ?? '';
                if (password.length < 8 || utf8.encode(password).length > 72) {
                  return 'Utilise au moins 8 caractères et au maximum 72 octets.';
                }
                return null;
              },
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _loading ? null : _register,
              child: Text(_loading ? 'Inscription…' : 'Créer le compte'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'admin_users_page.dart';
import 'api_config.dart';
import 'register_page.dart';
import 'student_courses_page.dart';
import 'teacher/teacher_courses_page.dart';

void main() {
  runApp(const MaterialApp(home: LoginPage()));
}

void _logout(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const LoginPage()),
    (_) => false,
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _loading = false;
  String? _error;
  Future<Map<String, dynamic>> _loadProfile(String token) async {
    final response = await http
        .get(
          Uri.parse('$apiBaseUrl/api/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));

    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw FormatException(
        data['message'] as String? ?? 'Impossible de récupérer le profil.',
      );
    }

    return data['user'] as Map<String, dynamic>;
  }

  Future<void> _login() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Saisis ton email et ton mot de passe.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await http
          .post(
            Uri.parse('$apiBaseUrl/api/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': _email.text.trim(),
              'password': _password.text,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;

      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

      if (response.statusCode != 200) {
        setState(() {
          _error = data['message'] as String? ?? 'Connexion refusée.';
        });
        return;
      }

      final token = data['token'] as String;
      final user = await _loadProfile(token);

      if (!mounted) return;
      if (user['role'] == 'admin') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (context) => AdminUsersPage(
              token: token,
              currentUserId: user['id'].toString(),
              onLogout: () => _logout(context),
            ),
          ),
        );
        return;
      }
      if (user['role'] == 'teacher') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (context) => TeacherCoursesPage(
              token: token,
              teacherName: user['full_name']?.toString() ?? 'Enseignant',
              onLogout: () => _logout(context),
            ),
          ),
        );
        return;
      }
      if (user['role'] == 'student') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (context) =>
                StudentCoursesPage(onLogout: () => _logout(context)),
          ),
        );
        return;
      }

      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: const Text('Accueil'),
              actions: [
                IconButton(
                  tooltip: 'Se déconnecter',
                  onPressed: () => _logout(context),
                  icon: const Icon(Icons.logout),
                ),
              ],
            ),
            body: Center(child: Text('Bienvenue, ${user['full_name']} !')),
          ),
        ),
      );
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Connexion impossible. Vérifie que le serveur est lancé.';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connexion E-Learning')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Mot de passe'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _loading ? null : _login,
            child: Text(_loading ? 'Connexion…' : 'Se connecter'),
          ),
          TextButton(
            onPressed: _loading
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const RegisterPage(),
                    ),
                  ),
            child: const Text('Créer un compte étudiant'),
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
    );
  }
}

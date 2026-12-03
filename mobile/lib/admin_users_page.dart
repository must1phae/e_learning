import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({
    super.key,
    required this.token,
    required this.currentUserId,
    required this.onLogout,
  });

  final String token;
  final String currentUserId;
  final VoidCallback onLogout;

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  late Future<List<Map<String, dynamic>>> _users = _loadUsers();
  bool _updatingAccount = false;

  Future<void> _updateAccount(String id, String name, bool isActive) {
    final endpoint = isActive ? 'deactivate' : 'reactivate';
    return _confirmAccountChange(
      action: isActive ? 'Désactiver' : 'Réactiver',
      description: isActive
          ? "$name perdra l'accès à la plateforme."
          : '$name pourra de nouveau se connecter.',
      successMessage: isActive ? 'Compte désactivé.' : 'Compte réactivé.',
      successStatus: 200,
      send: () => http.patch(
        Uri.parse('$apiBaseUrl/api/admin/users/$id/$endpoint'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ),
    );
  }

  Future<void> _deleteAccount(String id, String name) {
    return _confirmAccountChange(
      action: 'Supprimer',
      description: 'Le compte de $name sera supprimé définitivement.',
      successMessage: 'Compte supprimé.',
      successStatus: 204,
      send: () => http.delete(
        Uri.parse('$apiBaseUrl/api/admin/users/$id'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ),
    );
  }

  Future<void> _confirmAccountChange({
    required String action,
    required String description,
    required String successMessage,
    required int successStatus,
    required Future<http.Response> Function() send,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action le compte ?'),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _updatingAccount) return;

    setState(() => _updatingAccount = true);
    var message = 'Impossible de terminer cette action.';
    try {
      final response = await send().timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (response.statusCode == successStatus) {
        _reloadUsers();
        message = successMessage;
      } else {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map && data['message'] is String) {
          message = data['message'] as String;
        }
      }
    } on Exception {
      message = 'Mise à jour non confirmée. La liste va être actualisée.';
      if (mounted) _reloadUsers();
    } finally {
      if (mounted) setState(() => _updatingAccount = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _reloadUsers() {
    final users = _loadUsers();
    setState(() {
      _users = users;
    });
  }

  Future<List<Map<String, dynamic>>> _loadUsers() async {
    final response = await http
        .get(
          Uri.parse('$apiBaseUrl/api/admin/users'),
          headers: {'Authorization': 'Bearer ${widget.token}'},
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode == 401) {
      throw const FormatException('Session expirée. Reconnecte-toi.');
    }
    if (response.statusCode == 403) {
      throw const FormatException('Accès réservé aux administrateurs actifs.');
    }
    if (response.statusCode != 200) {
      throw const FormatException('Impossible de charger les comptes.');
    }

    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return (data['users'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comptes utilisateurs'),
        actions: [
          IconButton(
            tooltip: 'Se déconnecter',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _users,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is FormatException
                        ? error.message
                        : 'Impossible de charger les comptes.',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: _reloadUsers,
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            );
          }

          final users = snapshot.requireData;
          if (users.isEmpty) {
            return const Center(child: Text('Aucun compte à afficher.'));
          }
          return ListView.builder(
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index];
              final id = user['id'].toString();
              final isActive = user['is_active'] == true;
              final role = switch (user['role']) {
                'student' => 'Étudiant',
                'teacher' => 'Enseignant',
                'admin' => 'Administrateur',
                _ => 'Rôle inconnu',
              };
              final status = isActive ? 'Actif' : 'Désactivé';
              return ListTile(
                title: Text('${user['full_name']}'),
                subtitle: Text(
                  "${user['email']}\nID ${user['id']} · $role · $status",
                ),
                isThreeLine: true,
                trailing: id != widget.currentUserId
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: _updatingAccount
                                ? null
                                : () => _updateAccount(
                                    id,
                                    "${user['full_name']}",
                                    isActive,
                                  ),
                            child: Text(isActive ? 'Désactiver' : 'Réactiver'),
                          ),
                          IconButton(
                            tooltip: 'Supprimer',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: _updatingAccount
                                ? null
                                : () => _deleteAccount(
                                    id,
                                    "${user['full_name']}",
                                  ),
                          ),
                        ],
                      )
                    : null,
              );
            },
          );
        },
      ),
    );
  }
}

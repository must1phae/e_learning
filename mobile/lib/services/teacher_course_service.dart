import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api_config.dart';
import '../models/teacher_models.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class TeacherCourseService {
  TeacherCourseService({
    required this.token,
    http.Client? client,
    String? baseUrl,
  }) : _client = client ?? http.Client(),
       _baseUrl = baseUrl ?? apiBaseUrl;

  final String token;
  final http.Client _client;
  final String _baseUrl;

  static const _timeout = Duration(seconds: 10);

  Map<String, String> get _authHeaders => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, dynamic> _decodeObject(http.Response response) {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw const ApiException('Réponse du serveur invalide.');
  }

  Never _throwForError(http.Response response, String fallbackMessage) {
    if (response.statusCode == 401) {
      throw const ApiException(
        'Session expirée. Reconnecte-toi.',
        statusCode: 401,
      );
    }
    try {
      final data = _decodeObject(response);
      final msg = data['message'] as String?;
      throw ApiException(
        msg ?? fallbackMessage,
        statusCode: response.statusCode,
      );
    } on ApiException {
      rethrow;
    } on FormatException {
      throw ApiException(fallbackMessage, statusCode: response.statusCode);
    }
  }

  Future<T> _runRequest<T>(
    Future<http.Response> Function() request,
    T Function(Map<String, dynamic> data) onSuccess,
    String fallbackError, {
    int expectedStatus = 200,
  }) async {
    try {
      final response = await request().timeout(_timeout);
      if (response.statusCode == expectedStatus) {
        final data = _decodeObject(response);
        return onSuccess(data);
      }
      _throwForError(response, fallbackError);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'Le serveur met trop de temps à répondre. Réessaie.',
      );
    } on FormatException {
      throw const ApiException('Réponse du serveur illisible.');
    } catch (_) {
      throw const ApiException(
        'Connexion impossible. Vérifie ta connexion au serveur.',
      );
    }
  }

  Future<List<TeacherCourse>> fetchMyCourses() {
    return _runRequest(
      () => _client.get(_uri('/api/courses/mine'), headers: _authHeaders),
      (data) {
        final raw = data['courses'] as List<dynamic>? ?? const [];
        return raw
            .whereType<Map<String, dynamic>>()
            .map(TeacherCourse.fromJson)
            .toList();
      },
      'Impossible de charger tes cours.',
    );
  }

  Future<TeacherCourse> fetchCourseDetail(String courseId) {
    return _runRequest(
      () => _client.get(_uri('/api/courses/$courseId'), headers: _authHeaders),
      (data) =>
          TeacherCourse.fromJson(data['course'] as Map<String, dynamic>),
      'Impossible de charger les détails du cours.',
    );
  }

  Future<TeacherCourse> createCourse({
    required String title,
    String? description,
    String? imagePath,
    String status = 'draft',
  }) {
    return _runRequest(
      () => _client.post(
        _uri('/api/courses'),
        headers: _authHeaders,
        body: jsonEncode({
          'title': title,
          'description': description,
          'image_path': imagePath,
          'status': status,
        }),
      ),
      (data) =>
          TeacherCourse.fromJson(data['course'] as Map<String, dynamic>),
      'Impossible de créer le cours.',
      expectedStatus: 201,
    );
  }

  Future<TeacherCourse> updateCourse(
    String courseId, {
    String? title,
    String? description,
    String? imagePath,
    String? status,
  }) {
    final body = <String, dynamic>{};
    if (title != null) body['title'] = title;
    if (description != null) body['description'] = description;
    if (imagePath != null) body['image_path'] = imagePath;
    if (status != null) body['status'] = status;

    return _runRequest(
      () => _client.put(
        _uri('/api/courses/$courseId'),
        headers: _authHeaders,
        body: jsonEncode(body),
      ),
      (data) =>
          TeacherCourse.fromJson(data['course'] as Map<String, dynamic>),
      'Impossible de mettre à jour le cours.',
    );
  }

  Future<TeacherCourse> publishCourse(String courseId) {
    return _runRequest(
      () => _client.patch(
        _uri('/api/courses/$courseId/publish'),
        headers: _authHeaders,
      ),
      (data) =>
          TeacherCourse.fromJson(data['course'] as Map<String, dynamic>),
      'Impossible de publier le cours.',
    );
  }

  Future<TeacherCourse> unpublishCourse(String courseId) {
    return _runRequest(
      () => _client.patch(
        _uri('/api/courses/$courseId/unpublish'),
        headers: _authHeaders,
      ),
      (data) =>
          TeacherCourse.fromJson(data['course'] as Map<String, dynamic>),
      'Impossible de repasser le cours en brouillon.',
    );
  }

  Future<void> deleteCourse(String courseId) {
    return _runRequest(
      () =>
          _client.delete(_uri('/api/courses/$courseId'), headers: _authHeaders),
      (_) {},
      'Impossible de supprimer le cours.',
    );
  }

  Future<TeacherLesson> createLesson(
    String courseId, {
    required String title,
    String? content,
    int? orderNumber,
  }) {
    final body = <String, dynamic>{
      'title': title,
      'content': content,
    };
    if (orderNumber != null) {
      body['order_number'] = orderNumber;
    }
    return _runRequest(
      () => _client.post(
        _uri('/api/courses/$courseId/lessons'),
        headers: _authHeaders,
        body: jsonEncode(body),
      ),
      (data) =>
          TeacherLesson.fromJson(data['lesson'] as Map<String, dynamic>),
      'Impossible de créer la leçon.',
      expectedStatus: 201,
    );
  }

  Future<TeacherLesson> updateLesson(
    String lessonId, {
    String? title,
    String? content,
    int? orderNumber,
  }) {
    final body = <String, dynamic>{};
    if (title != null) body['title'] = title;
    if (content != null) body['content'] = content;
    if (orderNumber != null) body['order_number'] = orderNumber;

    return _runRequest(
      () => _client.put(
        _uri('/api/lessons/$lessonId'),
        headers: _authHeaders,
        body: jsonEncode(body),
      ),
      (data) =>
          TeacherLesson.fromJson(data['lesson'] as Map<String, dynamic>),
      'Impossible de mettre à jour la leçon.',
    );
  }

  Future<void> deleteLesson(String lessonId) {
    return _runRequest(
      () =>
          _client.delete(_uri('/api/lessons/$lessonId'), headers: _authHeaders),
      (_) {},
      'Impossible de supprimer la leçon.',
    );
  }

  Future<TeacherResource> addResource(
    String lessonId, {
    required String title,
    required String type,
    required String url,
    int? fileSize,
    int? durationSeconds,
  }) {
    final body = <String, dynamic>{
      'title': title,
      'type': type,
      'url': url,
    };
    if (fileSize != null) body['file_size'] = fileSize;
    if (durationSeconds != null) body['duration_seconds'] = durationSeconds;

    return _runRequest(
      () => _client.post(
        _uri('/api/lessons/$lessonId/resources'),
        headers: _authHeaders,
        body: jsonEncode(body),
      ),
      (data) =>
          TeacherResource.fromJson(data['resource'] as Map<String, dynamic>),
      'Impossible d’ajouter la ressource.',
      expectedStatus: 201,
    );
  }

  Future<void> deleteResource({
    required String lessonId,
    required String type,
    required String resourceId,
  }) {
    return _runRequest(
      () => _client.delete(
        _uri('/api/lessons/$lessonId/resources/$type/$resourceId'),
        headers: _authHeaders,
      ),
      (_) {},
      'Impossible de supprimer la ressource.',
    );
  }
}

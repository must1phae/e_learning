import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'models/teacher_models.dart';

class StudentCourseDetailPage extends StatefulWidget {
  const StudentCourseDetailPage({super.key, required this.courseId});

  final String courseId;

  @override
  State<StudentCourseDetailPage> createState() =>
      _StudentCourseDetailPageState();
}

class _StudentCourseDetailPageState extends State<StudentCourseDetailPage> {
  late Future<TeacherCourse> _course = _loadCourse();

  Future<TeacherCourse> _loadCourse() async {
    final response = await http
        .get(Uri.parse('$apiBaseUrl/api/courses/${widget.courseId}'))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw const FormatException('Impossible de charger le cours.');
    }

    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return TeacherCourse.fromJson(data['course'] as Map<String, dynamic>);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Détail du cours')),
      body: FutureBuilder<TeacherCourse>(
        future: _course,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Impossible de charger le cours.'),
                  TextButton(
                    onPressed: () => setState(() => _course = _loadCourse()),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            );
          }

          final course = snapshot.requireData;
          final description = course.description;
          final theme = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(course.title, style: theme.headlineSmall),
              if (course.teacherName case final teacherName?)
                Text(teacherName, style: theme.titleMedium),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(description),
              ],
              const SizedBox(height: 24),
              Text('Leçons', style: theme.titleLarge),
              if (course.lessons.isEmpty)
                const Text('Aucune leçon disponible.'),
              for (final lesson in course.lessons)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text('${lesson.orderNumber}. ${lesson.title}'),
                ),
            ],
          );
        },
      ),
    );
  }
}

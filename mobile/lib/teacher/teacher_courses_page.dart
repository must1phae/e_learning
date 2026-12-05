import 'package:flutter/material.dart';

import '../models/teacher_models.dart';
import '../services/teacher_course_service.dart';
import 'teacher_course_detail_page.dart';
import 'teacher_course_form_page.dart';

class TeacherCoursesPage extends StatefulWidget {
  const TeacherCoursesPage({
    super.key,
    required this.token,
    required this.teacherName,
    required this.onLogout,
    this.service,
  });

  final String token;
  final String teacherName;
  final VoidCallback onLogout;
  final TeacherCourseService? service;

  @override
  State<TeacherCoursesPage> createState() => _TeacherCoursesPageState();
}

class _TeacherCoursesPageState extends State<TeacherCoursesPage> {
  late final TeacherCourseService _service =
      widget.service ?? TeacherCourseService(token: widget.token);
  late Future<List<TeacherCourse>> _coursesFuture = _loadCourses();

  String _statusFilter = 'all';
  bool _busy = false;

  Future<List<TeacherCourse>> _loadCourses() async {
    try {
      return await _service.fetchMyCourses();
    } on ApiException catch (e) {
      if (e.statusCode == 401 && mounted) {
        widget.onLogout();
      }
      rethrow;
    }
  }

  void _reload() {
    setState(() {
      _coursesFuture = _loadCourses();
    });
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openCreateCourse() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => TeacherCourseFormPage(service: _service),
      ),
    );
    if (created == true) {
      _reload();
      _showSnack('Cours créé avec succès.');
    }
  }

  Future<void> _openCourseDetail(TeacherCourse course) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => TeacherCourseDetailPage(
          service: _service,
          courseId: course.id,
          onSessionExpired: widget.onLogout,
        ),
      ),
    );
    if (changed == true) {
      _reload();
    }
  }

  Future<void> _togglePublish(TeacherCourse course) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (course.isPublished) {
        await _service.unpublishCourse(course.id);
        _showSnack('Cours repassé en brouillon.');
      } else {
        await _service.publishCourse(course.id);
        _showSnack('Cours publié dans le catalogue.');
      }
      _reload();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onLogout();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteCourse(TeacherCourse course) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer le cours ?'),
        content: Text(
          'Le cours "${course.title}" et tout son contenu seront supprimés définitivement.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || _busy) return;

    setState(() => _busy = true);
    try {
      await _service.deleteCourse(course.id);
      _reload();
      _showSnack('Cours supprimé.');
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onLogout();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Espace enseignant'),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Se déconnecter',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _openCreateCourse,
        icon: const Icon(Icons.add),
        label: const Text('Nouveau cours'),
      ),
      body: FutureBuilder<List<TeacherCourse>>(
        future: _coursesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      snapshot.error.toString(),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _reload,
                      child: const Text('Réessayer'),
                    ),
                  ],
                ),
              ),
            );
          }

          final allCourses = snapshot.requireData;
          final publishedCount = allCourses.where((c) => c.isPublished).length;
          final draftCount = allCourses.where((c) => c.isDraft).length;

          final filteredCourses = switch (_statusFilter) {
            'published' => allCourses.where((c) => c.isPublished).toList(),
            'draft' => allCourses.where((c) => c.isDraft).toList(),
            _ => allCourses,
          };

          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              children: [
                Text(
                  'Bonjour, ${widget.teacherName}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${allCourses.length} cours · $publishedCount publié(s) · $draftCount brouillon(s)',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Tous'),
                      selected: _statusFilter == 'all',
                      onSelected: (_) => setState(() => _statusFilter = 'all'),
                    ),
                    ChoiceChip(
                      label: const Text('Brouillons'),
                      selected: _statusFilter == 'draft',
                      onSelected: (_) =>
                          setState(() => _statusFilter = 'draft'),
                    ),
                    ChoiceChip(
                      label: const Text('Publiés'),
                      selected: _statusFilter == 'published',
                      onSelected: (_) =>
                          setState(() => _statusFilter = 'published'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (allCourses.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Icon(Icons.school_outlined, size: 48),
                          const SizedBox(height: 12),
                          const Text(
                            'Tu n’as encore créé aucun cours.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _openCreateCourse,
                            icon: const Icon(Icons.add),
                            label: const Text('Créer mon premier cours'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (filteredCourses.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text('Aucun cours pour ce filtre.'),
                    ),
                  )
                else
                  for (final course in filteredCourses)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _openCourseDetail(course),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      course.title,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                  ),
                                  Chip(
                                    label: Text(switch (course.status) {
                                      'published' => 'Publié',
                                      'archived' => 'Archivé',
                                      _ => 'Brouillon',
                                    }),
                                  ),
                                ],
                              ),
                              if (course.description != null &&
                                  course.description!.trim().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  course.description!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                              const SizedBox(height: 10),
                              Text(
                                '${course.lessonCount} leçon(s) · ${course.enrollmentCount} inscrit(s)',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _togglePublish(course),
                                    icon: Icon(
                                      course.isPublished
                                          ? Icons.unpublished_outlined
                                          : Icons.publish_outlined,
                                    ),
                                    label: Text(
                                      course.isPublished
                                          ? 'Dépublier'
                                          : 'Publier',
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Gérer le contenu',
                                    icon: const Icon(Icons.chevron_right),
                                    onPressed: () => _openCourseDetail(course),
                                  ),
                                  IconButton(
                                    tooltip: 'Supprimer',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: _busy
                                        ? null
                                        : () => _deleteCourse(course),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

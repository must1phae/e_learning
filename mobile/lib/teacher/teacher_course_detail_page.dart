import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/teacher_models.dart';
import '../services/teacher_course_service.dart';
import 'teacher_course_form_page.dart';

class TeacherCourseDetailPage extends StatefulWidget {
  const TeacherCourseDetailPage({
    super.key,
    required this.service,
    required this.courseId,
    required this.onSessionExpired,
  });

  final TeacherCourseService service;
  final String courseId;
  final VoidCallback onSessionExpired;

  @override
  State<TeacherCourseDetailPage> createState() =>
      _TeacherCourseDetailPageState();
}

class _TeacherCourseDetailPageState extends State<TeacherCourseDetailPage> {
  late Future<TeacherCourse> _courseFuture;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _courseFuture = _loadDetail();
  }

  Future<TeacherCourse> _loadDetail() async {
    try {
      return await widget.service.fetchCourseDetail(widget.courseId);
    } on ApiException catch (e) {
      if (e.statusCode == 401 && mounted) {
        widget.onSessionExpired();
      }
      rethrow;
    }
  }

  void _refresh() {
    setState(() {
      _courseFuture = _loadDetail();
    });
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _togglePublish(TeacherCourse course) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (course.isPublished) {
        await widget.service.unpublishCourse(course.id);
        _showSnack('Cours repassé en brouillon.');
      } else {
        await widget.service.publishCourse(course.id);
        _showSnack('Cours publié dans le catalogue.');
      }
      _changed = true;
      _refresh();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onSessionExpired();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editCourse(TeacherCourse course) async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => TeacherCourseFormPage(
          service: widget.service,
          course: course,
        ),
      ),
    );
    if (updated == true) {
      _changed = true;
      _refresh();
      _showSnack('Cours mis à jour.');
    }
  }

  Future<void> _deleteCourse(TeacherCourse course) async {
    final confirmed = await _confirmAction(
      title: 'Supprimer le cours ?',
      content:
          'Le cours "${course.title}" ainsi que ses leçons et ressources associées seront supprimés définitivement.',
      confirmLabel: 'Supprimer',
    );
    if (!confirmed || _busy) return;

    setState(() => _busy = true);
    try {
      await widget.service.deleteCourse(course.id);
      if (!mounted) return;
      _showSnack('Cours supprimé.');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onSessionExpired();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openLessonDialog({TeacherLesson? lesson}) async {
    final formKey = GlobalKey<FormState>();
    final titleCtrl = TextEditingController(text: lesson?.title ?? '');
    final contentCtrl = TextEditingController(text: lesson?.content ?? '');
    final orderCtrl = TextEditingController(
      text: lesson != null ? lesson.orderNumber.toString() : '',
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(lesson == null ? 'Nouvelle leçon' : 'Modifier la leçon'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: titleCtrl,
                  maxLength: 150,
                  decoration: const InputDecoration(
                    labelText: 'Titre de la leçon *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return 'Le titre est obligatoire.';
                    if (t.length > 150) return 'Maximum 150 caractères.';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: contentCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Contenu / Résumé',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: orderCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Numéro d’ordre (optionnel)',
                    hintText: 'Auto si laissé vide',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return null;
                    final parsed = int.tryParse(t);
                    if (parsed == null || parsed <= 0) {
                      return 'Saisis un entier positif (> 0).';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: Text(lesson == null ? 'Ajouter' : 'Enregistrer'),
          ),
        ],
      ),
    );

    if (result != true || !mounted) {
      titleCtrl.dispose();
      contentCtrl.dispose();
      orderCtrl.dispose();
      return;
    }

    final title = titleCtrl.text.trim();
    final content = contentCtrl.text.trim();
    final orderText = orderCtrl.text.trim();
    final orderNumber = orderText.isEmpty ? null : int.parse(orderText);

    titleCtrl.dispose();
    contentCtrl.dispose();
    orderCtrl.dispose();

    setState(() => _busy = true);
    try {
      if (lesson == null) {
        await widget.service.createLesson(
          widget.courseId,
          title: title,
          content: content.isEmpty ? null : content,
          orderNumber: orderNumber,
        );
        _showSnack('Leçon ajoutée.');
      } else {
        await widget.service.updateLesson(
          lesson.id,
          title: title,
          content: content,
          orderNumber: orderNumber,
        );
        _showSnack('Leçon mise à jour.');
      }
      _changed = true;
      _refresh();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onSessionExpired();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteLesson(TeacherLesson lesson) async {
    final confirmed = await _confirmAction(
      title: 'Supprimer la leçon ?',
      content:
          'La leçon "${lesson.title}" et ses ressources PDF/vidéo seront supprimées.',
      confirmLabel: 'Supprimer',
    );
    if (!confirmed || _busy) return;

    setState(() => _busy = true);
    try {
      await widget.service.deleteLesson(lesson.id);
      _changed = true;
      _refresh();
      _showSnack('Leçon supprimée.');
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onSessionExpired();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAddResourceDialog(TeacherLesson lesson) async {
    final formKey = GlobalKey<FormState>();
    final titleCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final durationCtrl = TextEditingController();
    var selectedType = 'pdf';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ajouter une ressource'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedType,
                    decoration: const InputDecoration(
                      labelText: 'Type de ressource *',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'pdf', child: Text('Document PDF')),
                      DropdownMenuItem(value: 'video', child: Text('Vidéo')),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => selectedType = value);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: selectedType == 'pdf'
                          ? 'Titre du document PDF *'
                          : 'Titre de la vidéo *',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      final maxLen = selectedType == 'pdf' ? 255 : 150;
                      if (t.isEmpty) return 'Le titre est obligatoire.';
                      if (t.length > maxLen) {
                        return 'Maximum $maxLen caractères.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: selectedType == 'pdf'
                          ? 'URL du PDF *'
                          : 'URL de la vidéo *',
                      hintText: 'https://...',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      final uri = Uri.tryParse(t);
                      if (uri == null ||
                          !uri.hasScheme ||
                          (uri.scheme != 'http' && uri.scheme != 'https') ||
                          uri.host.isEmpty) {
                        return 'Saisis une URL valide (http:// ou https://).';
                      }
                      return null;
                    },
                  ),
                  if (selectedType == 'video') ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: durationCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Durée en secondes (optionnel)',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final t = v?.trim() ?? '';
                        if (t.isEmpty) return null;
                        final parsed = int.tryParse(t);
                        if (parsed == null || parsed < 0) {
                          return 'Saisis un entier positif ou nul.';
                        }
                        return null;
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      titleCtrl.dispose();
      urlCtrl.dispose();
      durationCtrl.dispose();
      return;
    }

    final title = titleCtrl.text.trim();
    final url = urlCtrl.text.trim();
    final durationText = durationCtrl.text.trim();
    final durationSeconds =
        selectedType == 'video' && durationText.isNotEmpty
        ? int.parse(durationText)
        : null;

    titleCtrl.dispose();
    urlCtrl.dispose();
    durationCtrl.dispose();

    setState(() => _busy = true);
    try {
      await widget.service.addResource(
        lesson.id,
        title: title,
        type: selectedType,
        url: url,
        durationSeconds: durationSeconds,
      );
      _changed = true;
      _refresh();
      _showSnack(
        selectedType == 'pdf' ? 'Document PDF ajouté.' : 'Vidéo ajoutée.',
      );
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onSessionExpired();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteResource(TeacherResource resource) async {
    final confirmed = await _confirmAction(
      title: 'Supprimer la ressource ?',
      content: 'Supprimer "${resource.title}" de cette leçon ?',
      confirmLabel: 'Supprimer',
    );
    if (!confirmed || _busy) return;

    setState(() => _busy = true);
    try {
      await widget.service.deleteResource(
        lessonId: resource.lessonId,
        type: resource.type,
        resourceId: resource.id,
      );
      _changed = true;
      _refresh();
      _showSnack('Ressource supprimée.');
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        widget.onSessionExpired();
        return;
      }
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openResourceUrl(TeacherResource resource) async {
    final uri = Uri.tryParse(resource.url);
    if (uri == null) {
      _showSnack('Lien invalide ou indisponible.');
      return;
    }
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        _showSnack('Impossible d’ouvrir cette ressource sur l’appareil.');
      }
    } catch (_) {
      _showSnack('Ressource indisponible ou aucune application compatible.');
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String content,
    required String confirmLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_changed);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Gestion du cours'),
          actions: [
            IconButton(
              tooltip: 'Actualiser',
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<TeacherCourse>(
          future: _courseFuture,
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
                      const Icon(Icons.error_outline, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        snapshot.error.toString(),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _refresh,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final course = snapshot.requireData;
            final statusLabel = switch (course.status) {
              'published' => 'Publié',
              'archived' => 'Archivé',
              _ => 'Brouillon',
            };

            return RefreshIndicator(
              onRefresh: () async => _refresh(),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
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
                                  ).textTheme.titleLarge,
                                ),
                              ),
                              Chip(label: Text(statusLabel)),
                            ],
                          ),
                          if (course.description != null &&
                              course.description!.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(course.description!),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            '${course.lessons.length} leçon(s) · ${course.enrollmentCount} inscrit(s)',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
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
                                      ? 'Repasser en brouillon'
                                      : 'Publier',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _editCourse(course),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Modifier'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _deleteCourse(course),
                                icon: const Icon(Icons.delete_outline),
                                label: const Text('Supprimer'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Leçons et ressources',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : () => _openLessonDialog(),
                        icon: const Icon(Icons.add),
                        label: const Text('Ajouter une leçon'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (course.lessons.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            const Icon(Icons.menu_book_outlined, size: 42),
                            const SizedBox(height: 8),
                            const Text(
                              'Aucune leçon pour ce cours.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _openLessonDialog(),
                              child: const Text('Créer la première leçon'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final lesson in course.lessons)
                      Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ExpansionTile(
                          initiallyExpanded: true,
                          title: Text(
                            'Leçon ${lesson.orderNumber} · ${lesson.title}',
                          ),
                          subtitle: Text(
                            '${lesson.pdfCount} PDF · ${lesson.videoCount} vidéo(s)',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Modifier la leçon',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: _busy
                                    ? null
                                    : () => _openLessonDialog(lesson: lesson),
                              ),
                              IconButton(
                                tooltip: 'Supprimer la leçon',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: _busy
                                    ? null
                                    : () => _deleteLesson(lesson),
                              ),
                            ],
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            16,
                          ),
                          children: [
                            if (lesson.content != null &&
                                lesson.content!.trim().isNotEmpty) ...[
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(lesson.content!),
                              ),
                              const SizedBox(height: 12),
                            ],
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Ressources pédagogiques',
                                  style: Theme.of(context).textTheme.labelLarge,
                                ),
                                TextButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _openAddResourceDialog(lesson),
                                  icon: const Icon(Icons.attach_file),
                                  label: const Text('PDF / Vidéo'),
                                ),
                              ],
                            ),
                            if (lesson.resources.isEmpty)
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Aucun document PDF ou vidéo ajouté.',
                                ),
                              )
                            else
                              for (final res in lesson.resources)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    res.isPdf
                                        ? Icons.picture_as_pdf_outlined
                                        : Icons.play_circle_outline,
                                  ),
                                  title: Text(res.title),
                                  subtitle: Text(
                                    res.url,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () => _openResourceUrl(res),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Ouvrir le lien',
                                        icon: const Icon(Icons.open_in_new),
                                        onPressed: () => _openResourceUrl(res),
                                      ),
                                      IconButton(
                                        tooltip: 'Supprimer la ressource',
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: _busy
                                            ? null
                                            : () => _deleteResource(res),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

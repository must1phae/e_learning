import 'package:flutter/material.dart';

import '../models/teacher_models.dart';
import '../services/teacher_course_service.dart';

class TeacherCourseFormPage extends StatefulWidget {
  const TeacherCourseFormPage({
    super.key,
    required this.service,
    this.course,
  });

  final TeacherCourseService service;
  final TeacherCourse? course;

  @override
  State<TeacherCourseFormPage> createState() => _TeacherCourseFormPageState();
}

class _TeacherCourseFormPageState extends State<TeacherCourseFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _imageController;

  late String _status;
  bool _submitting = false;
  String? _error;

  bool get _isEditing => widget.course != null;

  @override
  void initState() {
    super.initState();
    final course = widget.course;
    _titleController = TextEditingController(text: course?.title ?? '');
    _descriptionController = TextEditingController(
      text: course?.description ?? '',
    );
    _imageController = TextEditingController(text: course?.imagePath ?? '');
    _status = course?.status ?? 'draft';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _imageController.dispose();
    super.dispose();
  }

  String? _validateTitle(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Le titre du cours est obligatoire.';
    }
    if (trimmed.length > 150) {
      return 'Le titre ne doit pas dépasser 150 caractères.';
    }
    return null;
  }

  String? _validateOptionalUrl(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return 'Saisis une URL valide (http:// ou https://).';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    final title = _titleController.text.trim();
    final descriptionText = _descriptionController.text.trim();
    final imageText = _imageController.text.trim();

    try {
      if (_isEditing) {
        await widget.service.updateCourse(
          widget.course!.id,
          title: title,
          description: descriptionText.isEmpty ? '' : descriptionText,
          imagePath: imageText.isEmpty ? '' : imageText,
          status: _status,
        );
      } else {
        await widget.service.createCourse(
          title: title,
          description: descriptionText.isEmpty ? null : descriptionText,
          imagePath: imageText.isEmpty ? null : imageText,
          status: _status,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Modifier le cours' : 'Nouveau cours'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _titleController,
              enabled: !_submitting,
              maxLength: 150,
              decoration: const InputDecoration(
                labelText: 'Titre du cours *',
                hintText: 'Ex: Développement Mobile avec Flutter',
                border: OutlineInputBorder(),
              ),
              validator: _validateTitle,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descriptionController,
              enabled: !_submitting,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Objectifs et prérequis du cours...',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _imageController,
              enabled: !_submitting,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL de l’image (optionnel)',
                hintText: 'https://exemple.com/couverture.png',
                border: OutlineInputBorder(),
              ),
              validator: _validateOptionalUrl,
            ),
            const SizedBox(height: 16),
            if (_isEditing)
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(
                  labelText: 'Statut du cours',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'draft', child: Text('Brouillon')),
                  DropdownMenuItem(value: 'published', child: Text('Publié')),
                  DropdownMenuItem(value: 'archived', child: Text('Archivé')),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) setState(() => _status = value);
                      },
              )
            else
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Publier immédiatement'),
                subtitle: const Text(
                  'Un cours publié est visible dans le catalogue étudiant.',
                ),
                value: _status == 'published',
                onChanged: _submitting
                    ? null
                    : (value) {
                        setState(() => _status = value ? 'published' : 'draft');
                      },
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _submitting
                    ? 'Enregistrement…'
                    : (_isEditing
                          ? 'Enregistrer les modifications'
                          : 'Créer le cours'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

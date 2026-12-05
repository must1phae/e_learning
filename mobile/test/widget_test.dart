import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile/main.dart';
import 'package:mobile/services/teacher_course_service.dart';
import 'package:mobile/student_courses_page.dart';
import 'package:mobile/teacher/teacher_course_detail_page.dart';
import 'package:mobile/teacher/teacher_course_form_page.dart';
import 'package:mobile/teacher/teacher_courses_page.dart';

http.Response _jsonResponse(Object body, int statusCode) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    statusCode,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  testWidgets(
    'Student opens the selected course and returns to the catalogue',
    (WidgetTester tester) async {
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add(request.url.path);
        const flutter = {
          'id': '10',
          'title': 'Flutter',
          'teacher_name': 'Mustapha',
          'lesson_count': 1,
        };
        switch (request.url.path) {
          case '/api/courses':
            return _jsonResponse({
              'courses': [
                {'id': '9', 'title': 'SQL', 'lesson_count': 0},
                flutter,
              ],
            }, 200);
          case '/api/courses/10':
            return _jsonResponse({
              'course': {
                ...flutter,
                'description': 'Construire une application mobile',
                'lessons': [
                  {'id': '50', 'title': 'Les widgets', 'order_number': 1},
                ],
              },
            }, 200);
          default:
            fail('Unexpected request: ${request.url.path}');
        }
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(home: StudentCoursesPage(onLogout: () {})),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Flutter'));
        await tester.pumpAndSettle();
        expect(find.text('Flutter'), findsOneWidget);
        expect(find.text('Mustapha'), findsOneWidget);
        expect(find.text('Construire une application mobile'), findsOneWidget);
        expect(find.text('1. Les widgets'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Catalogue des cours'), findsOneWidget);
        expect(find.text('SQL'), findsOneWidget);
        expect(requests, ['/api/courses', '/api/courses/10']);
      }, () => client);
    },
  );

  testWidgets('LoginPage renders email, password and register button', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    expect(find.text('Connexion E-Learning'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Créer un compte étudiant'), findsOneWidget);
  });

  testWidgets('TeacherCoursesPage displays empty state when no courses exist', (
    WidgetTester tester,
  ) async {
    final mockClient = MockClient((request) async {
      expect(request.url.path, '/api/courses/mine');
      return _jsonResponse({'courses': []}, 200);
    });

    final service = TeacherCourseService(
      token: 'fake-token',
      client: mockClient,
      baseUrl: 'http://localhost:5000',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TeacherCoursesPage(
          token: 'fake-token',
          teacherName: 'Mohammed Ikkane',
          onLogout: () {},
          service: service,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Bonjour, Mohammed Ikkane'), findsOneWidget);
    expect(find.text('Tu n’as encore créé aucun cours.'), findsOneWidget);
    expect(find.text('Créer mon premier cours'), findsOneWidget);
  });

  testWidgets(
    'TeacherCoursesPage displays loaded courses and filters by status',
    (WidgetTester tester) async {
      final mockClient = MockClient((request) async {
        return _jsonResponse({
          'courses': [
            {
              'id': '1',
              'teacher_id': '2',
              'title': 'Cours Flutter Avancé',
              'description': 'Widgets et API REST',
              'status': 'published',
              'lesson_count': 3,
              'enrollment_count': 12,
            },
            {
              'id': '2',
              'teacher_id': '2',
              'title': 'Brouillon SQL',
              'description': 'En préparation',
              'status': 'draft',
              'lesson_count': 1,
              'enrollment_count': 0,
            },
          ],
        }, 200);
      });

      final service = TeacherCourseService(
        token: 'fake-token',
        client: mockClient,
        baseUrl: 'http://localhost:5000',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TeacherCoursesPage(
            token: 'fake-token',
            teacherName: 'Mohammed Ikkane',
            onLogout: () {},
            service: service,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Cours Flutter Avancé'), findsOneWidget);
      expect(find.text('Brouillon SQL'), findsOneWidget);

      await tester.tap(find.text('Publiés'));
      await tester.pumpAndSettle();

      expect(find.text('Cours Flutter Avancé'), findsOneWidget);
      expect(find.text('Brouillon SQL'), findsNothing);
    },
  );

  testWidgets('TeacherCoursesPage shows retry option on server error', (
    WidgetTester tester,
  ) async {
    final mockClient = MockClient((request) async {
      return _jsonResponse({'message': 'Erreur serveur test'}, 500);
    });

    final service = TeacherCourseService(
      token: 'fake-token',
      client: mockClient,
      baseUrl: 'http://localhost:5000',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TeacherCoursesPage(
          token: 'fake-token',
          teacherName: 'Mohammed Ikkane',
          onLogout: () {},
          service: service,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Erreur serveur test'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
  });

  testWidgets('TeacherCourseFormPage validates empty title before submitting', (
    WidgetTester tester,
  ) async {
    final mockClient = MockClient((request) async {
      fail('Should not call API when form is invalid');
    });

    final service = TeacherCourseService(
      token: 'fake-token',
      client: mockClient,
      baseUrl: 'http://localhost:5000',
    );

    await tester.pumpWidget(
      MaterialApp(home: TeacherCourseFormPage(service: service)),
    );

    await tester.tap(find.text('Créer le cours'));
    await tester.pumpAndSettle();

    expect(find.text('Le titre du cours est obligatoire.'), findsOneWidget);
  });

  testWidgets(
    'TeacherCourseDetailPage displays lessons, PDF and video resources',
    (WidgetTester tester) async {
      final mockClient = MockClient((request) async {
        expect(request.url.path, '/api/courses/10');
        return _jsonResponse({
          'course': {
            'id': '10',
            'teacher_id': '2',
            'title': 'Base de données PostgreSQL',
            'description': 'Relations et requêtes',
            'status': 'draft',
            'lesson_count': 1,
            'enrollment_count': 0,
            'lessons': [
              {
                'id': '50',
                'course_id': '10',
                'title': 'Modèle relationnel',
                'content': 'Clés primaires et étrangères',
                'order_number': 1,
                'resources': [
                  {
                    'id': '100',
                    'lesson_id': '50',
                    'title': 'Support SQL.pdf',
                    'type': 'pdf',
                    'url': 'https://example.com/sql.pdf',
                  },
                  {
                    'id': '200',
                    'lesson_id': '50',
                    'title': 'Vidéo jointures',
                    'type': 'video',
                    'url': 'https://example.com/video.mp4',
                  },
                ],
              },
            ],
          },
        }, 200);
      });

      final service = TeacherCourseService(
        token: 'fake-token',
        client: mockClient,
        baseUrl: 'http://localhost:5000',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TeacherCourseDetailPage(
            service: service,
            courseId: '10',
            onSessionExpired: () {},
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Base de données PostgreSQL'), findsOneWidget);
      expect(find.text('Leçon 1 · Modèle relationnel'), findsOneWidget);
      expect(find.text('Support SQL.pdf'), findsOneWidget);
      expect(find.text('Vidéo jointures'), findsOneWidget);

      for (final label in ['Ajouter une leçon', 'PDF / Vidéo']) {
        final button = find.text(label);
        await tester.scrollUntilVisible(button, 100);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Essai');
        await tester.tap(find.text('Annuler'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}

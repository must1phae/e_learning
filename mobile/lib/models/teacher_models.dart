class TeacherResource {
  const TeacherResource({
    required this.id,
    required this.lessonId,
    required this.title,
    required this.type,
    required this.url,
    this.fileSize,
    this.durationSeconds,
  });

  final String id;
  final String lessonId;
  final String title;
  final String type; // 'pdf' | 'video'
  final String url;
  final int? fileSize;
  final int? durationSeconds;

  bool get isPdf => type == 'pdf';
  bool get isVideo => type == 'video';

  factory TeacherResource.fromJson(Map<String, dynamic> json) {
    return TeacherResource(
      id: json['id'].toString(),
      lessonId: json['lesson_id'].toString(),
      title: (json['title'] ?? '').toString(),
      type: (json['type'] ?? 'pdf').toString(),
      url: (json['url'] ?? '').toString(),
      fileSize: json['file_size'] is num
          ? (json['file_size'] as num).toInt()
          : int.tryParse(json['file_size']?.toString() ?? ''),
      durationSeconds: json['duration_seconds'] is num
          ? (json['duration_seconds'] as num).toInt()
          : int.tryParse(json['duration_seconds']?.toString() ?? ''),
    );
  }
}

class TeacherLesson {
  const TeacherLesson({
    required this.id,
    required this.courseId,
    required this.title,
    required this.orderNumber,
    this.content,
    this.resources = const [],
  });

  final String id;
  final String courseId;
  final String title;
  final String? content;
  final int orderNumber;
  final List<TeacherResource> resources;

  int get pdfCount => resources.where((r) => r.isPdf).length;
  int get videoCount => resources.where((r) => r.isVideo).length;

  factory TeacherLesson.fromJson(Map<String, dynamic> json) {
    final rawResources = json['resources'] as List<dynamic>? ?? const [];
    return TeacherLesson(
      id: json['id'].toString(),
      courseId: json['course_id'].toString(),
      title: (json['title'] ?? '').toString(),
      content: json['content']?.toString(),
      orderNumber: json['order_number'] is num
          ? (json['order_number'] as num).toInt()
          : int.tryParse(json['order_number']?.toString() ?? '1') ?? 1,
      resources: rawResources
          .whereType<Map<String, dynamic>>()
          .map(TeacherResource.fromJson)
          .toList(),
    );
  }
}

class TeacherCourse {
  const TeacherCourse({
    required this.id,
    required this.teacherId,
    required this.title,
    required this.status,
    this.teacherName,
    this.description,
    this.imagePath,
    this.lessonCount = 0,
    this.enrollmentCount = 0,
    this.lessons = const [],
  });

  final String id;
  final String teacherId;
  final String? teacherName;
  final String title;
  final String? description;
  final String? imagePath;
  final String status; // 'draft' | 'published' | 'archived'
  final int lessonCount;
  final int enrollmentCount;
  final List<TeacherLesson> lessons;

  bool get isPublished => status == 'published';
  bool get isDraft => status == 'draft';
  bool get isArchived => status == 'archived';

  factory TeacherCourse.fromJson(Map<String, dynamic> json) {
    final rawLessons = json['lessons'] as List<dynamic>? ?? const [];
    final parsedLessons = rawLessons
        .whereType<Map<String, dynamic>>()
        .map(TeacherLesson.fromJson)
        .toList();

    final countFromJson = json['lesson_count'] is num
        ? (json['lesson_count'] as num).toInt()
        : int.tryParse(json['lesson_count']?.toString() ?? '');

    return TeacherCourse(
      id: json['id'].toString(),
      teacherId: json['teacher_id'].toString(),
      teacherName: json['teacher_name']?.toString(),
      title: (json['title'] ?? '').toString(),
      description: json['description']?.toString(),
      imagePath: json['image_path']?.toString(),
      status: (json['status'] ?? 'draft').toString(),
      lessonCount: countFromJson ?? parsedLessons.length,
      enrollmentCount: json['enrollment_count'] is num
          ? (json['enrollment_count'] as num).toInt()
          : int.tryParse(json['enrollment_count']?.toString() ?? '0') ?? 0,
      lessons: parsedLessons,
    );
  }
}

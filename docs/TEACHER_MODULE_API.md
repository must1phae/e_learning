# Module Enseignant — Cours, Leçons et Ressources Pédagogiques

**Responsable** : Mohammed Ikkane  
**Fonctionnalités couvertes** : F14 (Gestion des cours), F15 (Leçons et ressources PDF/vidéo), catalogue public compatible F6.  
**Branche** : `feature/mohammed-courses-content`

---

## 1. Règles métier et sécurité

1. **Authentification (`401`)** : Toutes les routes d'écriture et de gestion enseignant exigent un jeton Bearer JWT valide (`requireAuth`).
2. **Rôle (`403`)** : Seuls les comptes ayant `role = 'teacher'` accèdent aux opérations enseignant (`requireTeacher`). Un étudiant ou un autre rôle reçoit `403`.
3. **Propriété (`403`)** : Un enseignant ne peut consulter ses brouillons, modifier, publier/dépublier/archiver ou supprimer que **ses propres cours**, leçons et ressources (`courses.teacher_id === req.user.id`).
4. **Visibilité catalogue (`GET /api/courses`)** : Seuls les cours ayant `status = 'published'` sont exposés sur le catalogue public. Les brouillons (`draft`) et cours archivés (`archived`) ne sont jamais retournés publiquement.
5. **Ressources (`documents` et `videos`)** :
   - Les ressources PDF sont enregistrées dans la table `documents` (`file_name` = titre, `storage_path` = URL, `file_size` optionnel).
   - Les ressources vidéo sont enregistrées dans la table `videos` (`title` = titre, `video_url` = URL, `storage_path = NULL` pour respecter la contrainte SQL `check_video_source`, `duration_seconds` optionnel).

---

## 2. Contrats d'API (Exemples JSON et codes HTTP)

### A. Catalogue et gestion des cours

| Méthode | Route | Accès | Codes HTTP |
|---|---|---|---|
| `GET` | `/api/courses?search=...&teacher_id=...` | Public | `200`, `400` |
| `GET` | `/api/courses/mine` | Enseignant (`JWT`) | `200`, `401`, `403` |
| `GET` | `/api/courses/:id` | Public si publié, sinon propriétaire | `200`, `400`, `401`, `403`, `404` |
| `POST` | `/api/courses` | Enseignant (`JWT`) | `201`, `400`, `401`, `403` |
| `PUT` | `/api/courses/:id` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |
| `PATCH` | `/api/courses/:id/publish` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |
| `PATCH` | `/api/courses/:id/unpublish` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |
| `PATCH` | `/api/courses/:id/archive` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |
| `DELETE` | `/api/courses/:id` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |

#### Exemple `POST /api/courses`
Requête :
```json
{
  "title": "Architecture Flutter & API REST",
  "description": "Conception d'applications Android connectées à Express et PostgreSQL.",
  "image_path": "https://example.com/flutter.png",
  "status": "draft"
}
```
Réponse (`201`) :
```json
{
  "message": "Cours créé avec succès.",
  "course": {
    "id": "1",
    "teacher_id": "2",
    "teacher_name": "Prof. Mohammed Ikkane",
    "title": "Architecture Flutter & API REST",
    "description": "Conception d'applications Android connectées à Express et PostgreSQL.",
    "image_path": "https://example.com/flutter.png",
    "status": "draft",
    "lesson_count": 0,
    "enrollment_count": 0
  }
}
```

---

### B. Gestion des leçons

| Méthode | Route | Accès | Codes HTTP |
|---|---|---|---|
| `GET` | `/api/courses/:courseId/lessons` | Public si publié, sinon propriétaire | `200`, `400`, `401`, `403`, `404` |
| `POST` | `/api/courses/:courseId/lessons` | Enseignant propriétaire | `201`, `400`, `401`, `403`, `404`, `409` |
| `PUT` | `/api/lessons/:id` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404`, `409` |
| `DELETE` | `/api/lessons/:id` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |

#### Exemple `POST /api/courses/1/lessons`
Requête (`order_number` optionnel — calculé automatiquement si omis) :
```json
{
  "title": "Introduction aux requêtes HTTP",
  "content": "Utilisation du package http en Dart."
}
```
Réponse (`201`) :
```json
{
  "message": "Leçon créée avec succès.",
  "lesson": {
    "id": "1",
    "course_id": "1",
    "title": "Introduction aux requêtes HTTP",
    "content": "Utilisation du package http en Dart.",
    "order_number": 1,
    "documents": [],
    "videos": [],
    "resources": []
  }
}
```

---

### C. Ressources pédagogiques (PDF et Vidéos)

| Méthode | Route | Accès | Codes HTTP |
|---|---|---|---|
| `GET` | `/api/lessons/:id/resources` | Public si publié, sinon propriétaire | `200`, `400`, `401`, `403`, `404` |
| `POST` | `/api/lessons/:id/resources` | Enseignant propriétaire | `201`, `400`, `401`, `403`, `404` |
| `POST` | `/api/lessons/:id/documents` | Enseignant propriétaire | `201`, `400`, `401`, `403`, `404` |
| `POST` | `/api/lessons/:id/videos` | Enseignant propriétaire | `201`, `400`, `401`, `403`, `404` |
| `DELETE` | `/api/lessons/:lessonId/resources/:type/:resourceId` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |
| `DELETE` | `/api/documents/:id` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |
| `DELETE` | `/api/videos/:id` | Enseignant propriétaire | `200`, `400`, `401`, `403`, `404` |

#### Exemples `POST /api/lessons/1/resources`
PDF :
```json
{
  "title": "Support Cours HTTP.pdf",
  "type": "pdf",
  "url": "https://example.com/cours-http.pdf"
}
```
Vidéo :
```json
{
  "title": "Démonstration REST Flutter",
  "type": "video",
  "url": "https://www.youtube.com/watch?v=example123",
  "duration_seconds": 360
}
```

---

## 3. Sauvegarde et restauration PostgreSQL

Conformément à la répartition du plan projet, voici la procédure reproductible de sauvegarde et de restauration de la base `e_learning`.

### Sauvegarde (`pg_dump`)
```powershell
pg_dump -h localhost -U postgres -d e_learning -F p -f e_learning_backup.sql
```

### Restauration sur une base de test (`psql`)
```powershell
createdb -h localhost -U postgres e_learning_test
psql -h localhost -U postgres -d e_learning_test -f e_learning_backup.sql
```

### Vérification après restauration
```sql
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
  AND table_type = 'BASE TABLE'
ORDER BY table_name;
```
La base doit contenir les 12 tables du schéma (`answers`, `courses`, `documents`, `enrollments`, `lesson_progress`, `lessons`, `questions`, `quiz_attempts`, `quiz_responses`, `quizzes`, `users`, `videos`).

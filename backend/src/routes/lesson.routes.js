const express = require("express");
const pool = require("../config/database");
const requireAuth = require("../middlewares/requireAuth");
const requireTeacher = require("../middlewares/requireTeacher");
const {
    validateIdParam,
    isValidHttpUrl,
    normalizeOptionalString,
    resolveOptionalUser,
    parseIntInRange,
    formatDocumentResource,
    formatVideoResource,
    fetchLessonResources,
    fetchLessonsWithResources
} = require("../utils/courseHelpers");

const router = express.Router();

const MAX_PG_INT = 2147483647;

async function ensureCourseAccessForRead(req, res, course) {
    if (course.status === "published") {
        return true;
    }

    const auth = await resolveOptionalUser(req);
    if (auth.status === "invalid_token") {
        res.status(401).json({ message: "Jeton invalide ou expiré." });
        return false;
    }
    if (auth.status === "inactive") {
        res.status(403).json({ message: "Ce compte est désactivé." });
        return false;
    }
    if (!auth.user) {
        res.status(404).json({ message: "Cours introuvable." });
        return false;
    }
    if (String(course.teacher_id) !== String(auth.user.id)) {
        res.status(403).json({ message: "Ce cours n'est pas encore publié." });
        return false;
    }
    return true;
}

function requireCourseOwnerByParam(paramName) {
    return async (req, res, next) => {
        const courseId = req.params[paramName];
        try {
            const { rows: [course] } = await pool.query(
                "SELECT id, teacher_id, status FROM courses WHERE id = $1",
                [courseId]
            );
            if (!course) {
                return res.status(404).json({ message: "Cours introuvable." });
            }
            if (String(course.teacher_id) !== String(req.user.id)) {
                return res.status(403).json({
                    message: "Tu n'es pas autorisé à gérer ce cours."
                });
            }
            req.course = course;
            next();
        } catch (error) {
            console.error("Erreur de vérification du cours :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de vérifier le cours." });
        }
    };
}

async function requireLessonOwnership(req, res, next) {
    const lessonId = req.params.id ?? req.params.lessonId;
    try {
        const { rows: [row] } = await pool.query(
            `SELECT l.id, l.course_id, l.title, l.content, l.order_number, c.teacher_id
             FROM lessons l
             JOIN courses c ON c.id = l.course_id
             WHERE l.id = $1`,
            [lessonId]
        );
        if (!row) {
            return res.status(404).json({ message: "Leçon introuvable." });
        }
        if (String(row.teacher_id) !== String(req.user.id)) {
            return res.status(403).json({
                message: "Tu n'es pas autorisé à modifier cette leçon."
            });
        }
        req.lesson = row;
        next();
    } catch (error) {
        console.error("Erreur de vérification de la leçon :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de vérifier la leçon." });
    }
}

async function deleteResourceByTable({ table, id, teacherId, lessonIdFilter }) {
    const client = await pool.connect();
    try {
        const { rows: [row] } = await client.query(
            `SELECT r.id, r.lesson_id, c.teacher_id
             FROM ${table} r
             JOIN lessons l ON l.id = r.lesson_id
             JOIN courses c ON c.id = l.course_id
             WHERE r.id = $1`,
            [id]
        );

        if (!row || (lessonIdFilter && String(row.lesson_id) !== String(lessonIdFilter))) {
            return { status: 404, message: "Ressource introuvable." };
        }
        if (String(row.teacher_id) !== String(teacherId)) {
            return { status: 403, message: "Tu n'es pas autorisé à supprimer cette ressource." };
        }

        await client.query(`DELETE FROM ${table} WHERE id = $1`, [id]);
        return { status: 200, message: "Ressource supprimée avec succès." };
    } finally {
        client.release();
    }
}

// Lister les leçons et ressources d'un cours
router.get(
    "/courses/:courseId/lessons",
    validateIdParam("courseId", "Identifiant de cours"),
    async (req, res) => {
        const { courseId } = req.params;
        try {
            const { rows: [course] } = await pool.query(
                "SELECT id, teacher_id, status FROM courses WHERE id = $1",
                [courseId]
            );
            if (!course) {
                return res.status(404).json({ message: "Cours introuvable." });
            }
            if (!(await ensureCourseAccessForRead(req, res, course))) {
                return;
            }

            const lessons = await fetchLessonsWithResources(courseId);
            return res.status(200).json({ course_id: course.id, lessons });
        } catch (error) {
            console.error("Erreur de lecture des leçons :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de récupérer les leçons." });
        }
    }
);

// Créer une leçon dans un cours (enseignant propriétaire)
router.post(
    "/courses/:courseId/lessons",
    requireAuth,
    requireTeacher,
    validateIdParam("courseId", "Identifiant de cours"),
    requireCourseOwnerByParam("courseId"),
    async (req, res) => {
        const { courseId } = req.params;
        const { title, content, order_number } = req.body ?? {};

        if (typeof title !== "string" || !title.trim() || title.trim().length > 150) {
            return res.status(400).json({
                message: "Le titre de la leçon doit contenir entre 1 et 150 caractères."
            });
        }

        const normalizedContent = normalizeOptionalString(content);
        if (normalizedContent.invalid) {
            return res.status(400).json({ message: "Le contenu de la leçon doit être un texte." });
        }

        let explicitOrder = null;
        if (order_number !== undefined && order_number !== null) {
            explicitOrder = parseIntInRange(order_number, { min: 1, max: MAX_PG_INT });
            if (explicitOrder === null) {
                return res.status(400).json({
                    message: "Le numéro d'ordre doit être un entier positif."
                });
            }
        }

        const client = await pool.connect();
        try {
            await client.query("BEGIN");
            await client.query("SELECT id FROM courses WHERE id = $1 FOR UPDATE", [courseId]);

            let finalOrder = explicitOrder;
            if (finalOrder === null) {
                const { rows: [maxRow] } = await client.query(
                    "SELECT COALESCE(MAX(order_number), 0)::int AS max_order FROM lessons WHERE course_id = $1",
                    [courseId]
                );
                finalOrder = maxRow.max_order + 1;
            }

            const { rows: [created] } = await client.query(
                `INSERT INTO lessons (course_id, title, content, order_number)
                 VALUES ($1, $2, $3, $4)
                 RETURNING id, course_id, title, content, order_number, created_at, updated_at`,
                [courseId, title.trim(), normalizedContent.value, finalOrder]
            );

            await client.query("COMMIT");

            return res.status(201).json({
                message: "Leçon créée avec succès.",
                lesson: {
                    ...created,
                    documents: [],
                    videos: [],
                    resources: []
                }
            });
        } catch (error) {
            await client.query("ROLLBACK").catch(() => {});
            if (error.code === "23505") {
                return res.status(409).json({
                    message: "Une leçon occupe déjà ce numéro d'ordre dans ce cours."
                });
            }
            console.error("Erreur lors de la création de la leçon :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de créer la leçon." });
        } finally {
            client.release();
        }
    }
);

// Modifier une leçon
router.put(
    "/lessons/:id",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de leçon"),
    requireLessonOwnership,
    async (req, res) => {
        const { title, content, order_number } = req.body ?? {};
        const updates = [];
        const params = [];

        if (title !== undefined) {
            if (typeof title !== "string" || !title.trim() || title.trim().length > 150) {
                return res.status(400).json({
                    message: "Le titre de la leçon doit contenir entre 1 et 150 caractères."
                });
            }
            params.push(title.trim());
            updates.push(`title = $${params.length}`);
        }

        const normalizedContent = normalizeOptionalString(content);
        if (normalizedContent.provided) {
            if (normalizedContent.invalid) {
                return res.status(400).json({ message: "Le contenu de la leçon doit être un texte." });
            }
            params.push(normalizedContent.value);
            updates.push(`content = $${params.length}`);
        }

        if (order_number !== undefined) {
            const parsedOrder = parseIntInRange(order_number, { min: 1, max: MAX_PG_INT });
            if (parsedOrder === null) {
                return res.status(400).json({
                    message: "Le numéro d'ordre doit être un entier positif."
                });
            }
            params.push(parsedOrder);
            updates.push(`order_number = $${params.length}`);
        }

        if (updates.length === 0) {
            return res.status(400).json({ message: "Aucune donnée à mettre à jour." });
        }

        params.push(req.params.id);

        try {
            const { rows: [updated] } = await pool.query(
                `UPDATE lessons
                 SET ${updates.join(", ")}
                 WHERE id = $${params.length}
                 RETURNING id, course_id, title, content, order_number, created_at, updated_at`,
                params
            );

            return res.status(200).json({
                message: "Leçon mise à jour avec succès.",
                lesson: updated
            });
        } catch (error) {
            if (error.code === "23505") {
                return res.status(409).json({
                    message: "Une leçon occupe déjà ce numéro d'ordre dans ce cours."
                });
            }
            console.error("Erreur lors de la mise à jour de la leçon :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de mettre à jour la leçon." });
        }
    }
);

// Supprimer une leçon
router.delete(
    "/lessons/:id",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de leçon"),
    requireLessonOwnership,
    async (req, res) => {
        try {
            await pool.query("DELETE FROM lessons WHERE id = $1", [req.params.id]);
            return res.status(200).json({ message: "Leçon supprimée avec succès." });
        } catch (error) {
            console.error("Erreur lors de la suppression de la leçon :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de supprimer la leçon." });
        }
    }
);

// Lister les ressources (PDF + vidéos) d'une leçon
router.get(
    "/lessons/:id/resources",
    validateIdParam("id", "Identifiant de leçon"),
    async (req, res) => {
        const { id } = req.params;
        try {
            const { rows: [row] } = await pool.query(
                `SELECT l.id, c.teacher_id, c.status
                 FROM lessons l
                 JOIN courses c ON c.id = l.course_id
                 WHERE l.id = $1`,
                [id]
            );
            if (!row) {
                return res.status(404).json({ message: "Leçon introuvable." });
            }
            if (!(await ensureCourseAccessForRead(req, res, row))) {
                return;
            }

            const { docsByLesson, videosByLesson } = await fetchLessonResources([id]);
            const documents = docsByLesson.get(String(id)) ?? [];
            const videos = videosByLesson.get(String(id)) ?? [];
            const resources = [
                ...documents.map(formatDocumentResource),
                ...videos.map(formatVideoResource)
            ].sort((a, b) => new Date(a.created_at) - new Date(b.created_at));

            return res.status(200).json({
                lesson_id: row.id,
                documents,
                videos,
                resources
            });
        } catch (error) {
            console.error("Erreur de lecture des ressources :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de récupérer les ressources." });
        }
    }
);

async function insertPdfResource(lessonId, { title, url, fileSize }) {
    const { rows: [doc] } = await pool.query(
        `INSERT INTO documents (lesson_id, file_name, storage_path, file_size)
         VALUES ($1, $2, $3, $4)
         RETURNING id, lesson_id, file_name, storage_path, file_size, created_at`,
        [lessonId, title, url, fileSize]
    );
    return {
        document: doc,
        resource: formatDocumentResource(doc)
    };
}

async function insertVideoResource(lessonId, { title, url, durationSeconds }) {
    const { rows: [video] } = await pool.query(
        `INSERT INTO videos (lesson_id, title, storage_path, video_url, duration_seconds)
         VALUES ($1, $2, NULL, $3, $4)
         RETURNING id, lesson_id, title, storage_path, video_url, duration_seconds, created_at`,
        [lessonId, title, url, durationSeconds]
    );
    return {
        video,
        resource: formatVideoResource(video)
    };
}

// Ajouter une ressource unifiée (PDF ou Vidéo) à une leçon
router.post(
    "/lessons/:id/resources",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de leçon"),
    requireLessonOwnership,
    async (req, res) => {
        const { title, type, url, file_size, duration_seconds } = req.body ?? {};

        if (type !== "pdf" && type !== "video") {
            return res.status(400).json({
                message: "Le type de ressource doit être 'pdf' ou 'video'."
            });
        }

        const maxTitleLength = type === "pdf" ? 255 : 150;
        if (typeof title !== "string" || !title.trim() || title.trim().length > maxTitleLength) {
            return res.status(400).json({
                message: `Le titre doit contenir entre 1 et ${maxTitleLength} caractères.`
            });
        }

        if (!isValidHttpUrl(url)) {
            return res.status(400).json({
                message: "L'URL de la ressource doit commencer par http:// ou https://."
            });
        }

        let parsedFileSize = null;
        if (type === "pdf" && file_size !== undefined && file_size !== null) {
            parsedFileSize = parseIntInRange(file_size, { min: 0, max: Number.MAX_SAFE_INTEGER });
            if (parsedFileSize === null) {
                return res.status(400).json({
                    message: "La taille du fichier doit être un entier positif ou nul."
                });
            }
        }

        let parsedDuration = null;
        if (type === "video" && duration_seconds !== undefined && duration_seconds !== null) {
            parsedDuration = parseIntInRange(duration_seconds, { min: 0, max: MAX_PG_INT });
            if (parsedDuration === null) {
                return res.status(400).json({
                    message: "La durée en secondes doit être un entier positif ou nul."
                });
            }
        }

        try {
            if (type === "pdf") {
                const created = await insertPdfResource(req.params.id, {
                    title: title.trim(),
                    url: url.trim(),
                    fileSize: parsedFileSize
                });
                return res.status(201).json({
                    message: "Ressource PDF ajoutée avec succès.",
                    ...created
                });
            }

            const created = await insertVideoResource(req.params.id, {
                title: title.trim(),
                url: url.trim(),
                durationSeconds: parsedDuration
            });
            return res.status(201).json({
                message: "Ressource vidéo ajoutée avec succès.",
                ...created
            });
        } catch (error) {
            console.error("Erreur lors de l'ajout de la ressource :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible d'ajouter la ressource." });
        }
    }
);

// Endpoints explicites documents / vidéos (compatibles avec les tables SQL)
router.post(
    "/lessons/:id/documents",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de leçon"),
    requireLessonOwnership,
    async (req, res) => {
        const rawTitle = req.body?.file_name ?? req.body?.title;
        const rawUrl = req.body?.storage_path ?? req.body?.url;
        const fileSizeRaw = req.body?.file_size;

        if (typeof rawTitle !== "string" || !rawTitle.trim() || rawTitle.trim().length > 255) {
            return res.status(400).json({
                message: "Le nom du document PDF doit contenir entre 1 et 255 caractères."
            });
        }
        if (!isValidHttpUrl(rawUrl)) {
            return res.status(400).json({
                message: "L'URL du document PDF doit commencer par http:// ou https://."
            });
        }

        let parsedFileSize = null;
        if (fileSizeRaw !== undefined && fileSizeRaw !== null) {
            parsedFileSize = parseIntInRange(fileSizeRaw, { min: 0, max: Number.MAX_SAFE_INTEGER });
            if (parsedFileSize === null) {
                return res.status(400).json({
                    message: "La taille du fichier doit être un entier positif ou nul."
                });
            }
        }

        try {
            const created = await insertPdfResource(req.params.id, {
                title: rawTitle.trim(),
                url: rawUrl.trim(),
                fileSize: parsedFileSize
            });
            return res.status(201).json({
                message: "Ressource PDF ajoutée avec succès.",
                ...created
            });
        } catch (error) {
            console.error("Erreur ajout document :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible d'ajouter le document PDF." });
        }
    }
);

router.post(
    "/lessons/:id/videos",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de leçon"),
    requireLessonOwnership,
    async (req, res) => {
        const rawTitle = req.body?.title;
        const rawUrl = req.body?.video_url ?? req.body?.url;
        const durationRaw = req.body?.duration_seconds;

        if (typeof rawTitle !== "string" || !rawTitle.trim() || rawTitle.trim().length > 150) {
            return res.status(400).json({
                message: "Le titre de la vidéo doit contenir entre 1 et 150 caractères."
            });
        }
        if (!isValidHttpUrl(rawUrl)) {
            return res.status(400).json({
                message: "L'URL de la vidéo doit commencer par http:// ou https://."
            });
        }

        let parsedDuration = null;
        if (durationRaw !== undefined && durationRaw !== null) {
            parsedDuration = parseIntInRange(durationRaw, { min: 0, max: MAX_PG_INT });
            if (parsedDuration === null) {
                return res.status(400).json({
                    message: "La durée en secondes doit être un entier positif ou nul."
                });
            }
        }

        try {
            const created = await insertVideoResource(req.params.id, {
                title: rawTitle.trim(),
                url: rawUrl.trim(),
                durationSeconds: parsedDuration
            });
            return res.status(201).json({
                message: "Ressource vidéo ajoutée avec succès.",
                ...created
            });
        } catch (error) {
            console.error("Erreur ajout vidéo :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible d'ajouter la vidéo." });
        }
    }
);

router.delete(
    "/documents/:id",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de document"),
    async (req, res) => {
        try {
            const result = await deleteResourceByTable({
                table: "documents",
                id: req.params.id,
                teacherId: req.user.id
            });
            return res.status(result.status).json({ message: result.message });
        } catch (error) {
            console.error("Erreur suppression document :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de supprimer le document." });
        }
    }
);

router.delete(
    "/videos/:id",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de vidéo"),
    async (req, res) => {
        try {
            const result = await deleteResourceByTable({
                table: "videos",
                id: req.params.id,
                teacherId: req.user.id
            });
            return res.status(result.status).json({ message: result.message });
        } catch (error) {
            console.error("Erreur suppression vidéo :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de supprimer la vidéo." });
        }
    }
);

router.delete(
    "/lessons/:lessonId/resources/:type/:resourceId",
    requireAuth,
    requireTeacher,
    validateIdParam("lessonId", "Identifiant de leçon"),
    validateIdParam("resourceId", "Identifiant de ressource"),
    async (req, res) => {
        const { lessonId, type, resourceId } = req.params;
        if (type !== "pdf" && type !== "video") {
            return res.status(400).json({ message: "Le type doit être 'pdf' ou 'video'." });
        }
        const table = type === "pdf" ? "documents" : "videos";
        try {
            const result = await deleteResourceByTable({
                table,
                id: resourceId,
                teacherId: req.user.id,
                lessonIdFilter: lessonId
            });
            return res.status(result.status).json({ message: result.message });
        } catch (error) {
            console.error("Erreur suppression ressource :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de supprimer la ressource." });
        }
    }
);

module.exports = router;

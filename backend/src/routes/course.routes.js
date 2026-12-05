const express = require("express");
const pool = require("../config/database");
const requireAuth = require("../middlewares/requireAuth");
const requireTeacher = require("../middlewares/requireTeacher");
const {
    isValidBigIntId,
    validateIdParam,
    isValidHttpUrl,
    normalizeOptionalString,
    resolveOptionalUser,
    fetchLessonsWithResources
} = require("../utils/courseHelpers");

const router = express.Router();

const COURSE_SELECT_BASE = `
    SELECT
        c.id,
        c.teacher_id,
        u.full_name AS teacher_name,
        c.title,
        c.description,
        c.image_path,
        c.status,
        c.created_at,
        c.updated_at,
        COUNT(DISTINCT l.id)::int AS lesson_count,
        COUNT(DISTINCT e.id)::int AS enrollment_count
    FROM courses c
    JOIN users u ON u.id = c.teacher_id
    LEFT JOIN lessons l ON l.course_id = c.id
    LEFT JOIN enrollments e ON e.course_id = c.id AND e.status = 'active'
`;

async function requireCourseOwnership(req, res, next) {
    const { id } = req.params;
    try {
        const { rows: [course] } = await pool.query(
            "SELECT id, teacher_id, title, description, image_path, status, created_at, updated_at FROM courses WHERE id = $1",
            [id]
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
}

// Catalogue public : uniquement les cours publiés (compatible parcours étudiant)
router.get("/", async (req, res) => {
    const search = typeof req.query.search === "string" ? req.query.search.trim() : "";
    const teacherId = typeof req.query.teacher_id === "string" ? req.query.teacher_id.trim() : "";

    const conditions = ["c.status = 'published'"];
    const params = [];

    if (search) {
        params.push(`%${search}%`);
        const idx = params.length;
        conditions.push(`(c.title ILIKE $${idx} OR COALESCE(c.description, '') ILIKE $${idx})`);
    }

    if (teacherId) {
        if (!isValidBigIntId(teacherId)) {
            return res.status(400).json({ message: "Identifiant d'enseignant invalide." });
        }
        params.push(teacherId);
        conditions.push(`c.teacher_id = $${params.length}`);
    }

    try {
        const { rows } = await pool.query(
            `${COURSE_SELECT_BASE}
             WHERE ${conditions.join(" AND ")}
             GROUP BY c.id, u.full_name
             ORDER BY c.created_at DESC, c.id DESC`,
            params
        );

        return res.status(200).json({ courses: rows });
    } catch (error) {
        console.error("Erreur de lecture du catalogue :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de récupérer les cours publiés." });
    }
});

// Liste des cours de l'enseignant connecté (tous statuts)
router.get("/mine", requireAuth, requireTeacher, async (req, res) => {
    try {
        const { rows } = await pool.query(
            `${COURSE_SELECT_BASE}
             WHERE c.teacher_id = $1
             GROUP BY c.id, u.full_name
             ORDER BY c.updated_at DESC, c.id DESC`,
            [req.user.id]
        );

        return res.status(200).json({ courses: rows });
    } catch (error) {
        console.error("Erreur de lecture des cours enseignant :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de récupérer tes cours." });
    }
});

// Détail d'un cours (public si publié, propriétaire uniquement sinon)
router.get("/:id", validateIdParam("id", "Identifiant de cours"), async (req, res) => {
    const { id } = req.params;
    try {
        const { rows: [course] } = await pool.query(
            `${COURSE_SELECT_BASE}
             WHERE c.id = $1
             GROUP BY c.id, u.full_name`,
            [id]
        );

        if (!course) {
            return res.status(404).json({ message: "Cours introuvable." });
        }

        if (course.status !== "published") {
            const auth = await resolveOptionalUser(req);
            if (auth.status === "invalid_token") {
                return res.status(401).json({ message: "Jeton invalide ou expiré." });
            }
            if (auth.status === "inactive") {
                return res.status(403).json({ message: "Ce compte est désactivé." });
            }
            if (!auth.user) {
                return res.status(404).json({ message: "Cours introuvable." });
            }
            if (String(course.teacher_id) !== String(auth.user.id)) {
                return res.status(403).json({ message: "Ce cours n'est pas encore publié." });
            }
        }

        const lessons = await fetchLessonsWithResources(id);
        return res.status(200).json({ course: { ...course, lessons } });
    } catch (error) {
        console.error("Erreur de lecture du cours :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de récupérer ce cours." });
    }
});

// Créer un cours (enseignant)
router.post("/", requireAuth, requireTeacher, async (req, res) => {
    const { title, description, image_path, status } = req.body ?? {};

    if (typeof title !== "string" || !title.trim() || title.trim().length > 150) {
        return res.status(400).json({
            message: "Le titre du cours doit contenir entre 1 et 150 caractères."
        });
    }

    const desc = normalizeOptionalString(description);
    if (desc.invalid) {
        return res.status(400).json({ message: "La description doit être un texte valide." });
    }

    const image = normalizeOptionalString(image_path);
    if (image.invalid || (image.value !== null && !isValidHttpUrl(image.value))) {
        return res.status(400).json({
            message: "L'URL de l'image doit commencer par http:// ou https://."
        });
    }

    const initialStatus = status === undefined ? "draft" : status;
    if (initialStatus !== "draft" && initialStatus !== "published") {
        return res.status(400).json({
            message: "Le statut initial doit être 'draft' ou 'published'."
        });
    }

    try {
        const { rows: [created] } = await pool.query(
            `INSERT INTO courses (teacher_id, title, description, image_path, status)
             VALUES ($1, $2, $3, $4, $5)
             RETURNING id, teacher_id, title, description, image_path, status, created_at, updated_at`,
            [req.user.id, title.trim(), desc.value, image.value, initialStatus]
        );

        return res.status(201).json({
            message: "Cours créé avec succès.",
            course: {
                ...created,
                teacher_name: req.user.full_name,
                lesson_count: 0,
                enrollment_count: 0
            }
        });
    } catch (error) {
        console.error("Erreur lors de la création du cours :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de créer le cours." });
    }
});

// Modifier un cours (propriétaire uniquement)
router.put(
    "/:id",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de cours"),
    requireCourseOwnership,
    async (req, res) => {
        const { title, description, image_path, status } = req.body ?? {};
        const updates = [];
        const params = [];

        if (title !== undefined) {
            if (typeof title !== "string" || !title.trim() || title.trim().length > 150) {
                return res.status(400).json({
                    message: "Le titre du cours doit contenir entre 1 et 150 caractères."
                });
            }
            params.push(title.trim());
            updates.push(`title = $${params.length}`);
        }

        const desc = normalizeOptionalString(description);
        if (desc.provided) {
            if (desc.invalid) {
                return res.status(400).json({ message: "La description doit être un texte valide." });
            }
            params.push(desc.value);
            updates.push(`description = $${params.length}`);
        }

        const image = normalizeOptionalString(image_path);
        if (image.provided) {
            if (image.invalid || (image.value !== null && !isValidHttpUrl(image.value))) {
                return res.status(400).json({
                    message: "L'URL de l'image doit commencer par http:// ou https://."
                });
            }
            params.push(image.value);
            updates.push(`image_path = $${params.length}`);
        }

        if (status !== undefined) {
            if (!["draft", "published", "archived"].includes(status)) {
                return res.status(400).json({
                    message: "Le statut doit être 'draft', 'published' ou 'archived'."
                });
            }
            params.push(status);
            updates.push(`status = $${params.length}`);
        }

        if (updates.length === 0) {
            return res.status(400).json({
                message: "Aucune donnée à mettre à jour."
            });
        }

        params.push(req.params.id);

        try {
            const { rows: [updated] } = await pool.query(
                `UPDATE courses
                 SET ${updates.join(", ")}
                 WHERE id = $${params.length}
                 RETURNING id, teacher_id, title, description, image_path, status, created_at, updated_at`,
                params
            );

            return res.status(200).json({
                message: "Cours mis à jour avec succès.",
                course: updated
            });
        } catch (error) {
            console.error("Erreur lors de la mise à jour du cours :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de mettre à jour le cours." });
        }
    }
);

function changeCourseStatus(newStatus, successMessage) {
    return async (req, res) => {
        try {
            const { rows: [updated] } = await pool.query(
                `UPDATE courses
                 SET status = $2
                 WHERE id = $1
                 RETURNING id, teacher_id, title, description, image_path, status, created_at, updated_at`,
                [req.params.id, newStatus]
            );

            return res.status(200).json({
                message: successMessage,
                course: updated
            });
        } catch (error) {
            console.error("Erreur lors du changement de statut :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de modifier le statut du cours." });
        }
    };
}

router.patch(
    "/:id/publish",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de cours"),
    requireCourseOwnership,
    changeCourseStatus("published", "Cours publié avec succès.")
);

router.patch(
    "/:id/unpublish",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de cours"),
    requireCourseOwnership,
    changeCourseStatus("draft", "Cours repassé en brouillon.")
);

router.patch(
    "/:id/archive",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de cours"),
    requireCourseOwnership,
    changeCourseStatus("archived", "Cours archivé avec succès.")
);

// Supprimer un cours (propriétaire uniquement)
router.delete(
    "/:id",
    requireAuth,
    requireTeacher,
    validateIdParam("id", "Identifiant de cours"),
    requireCourseOwnership,
    async (req, res) => {
        try {
            await pool.query("DELETE FROM courses WHERE id = $1", [req.params.id]);
            return res.status(200).json({ message: "Cours supprimé avec succès." });
        } catch (error) {
            console.error("Erreur lors de la suppression du cours :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de supprimer le cours." });
        }
    }
);

module.exports = router;
module.exports.requireCourseOwnership = requireCourseOwnership;

const jwt = require("jsonwebtoken");
const pool = require("../config/database");

const MAX_BIGINT = 9223372036854775807n;

function isValidBigIntId(value) {
    if (typeof value !== "string" || !/^[1-9]\d{0,18}$/.test(value)) {
        return false;
    }
    return BigInt(value) <= MAX_BIGINT;
}

function validateIdParam(paramName, label) {
    return (req, res, next) => {
        const value = req.params[paramName];
        if (!isValidBigIntId(value)) {
            return res.status(400).json({ message: `${label} invalide.` });
        }
        next();
    };
}

function isValidHttpUrl(value) {
    if (typeof value !== "string") {
        return false;
    }
    const trimmed = value.trim();
    if (!trimmed) {
        return false;
    }
    try {
        const parsed = new URL(trimmed);
        return parsed.protocol === "http:" || parsed.protocol === "https:";
    } catch {
        return false;
    }
}

function normalizeOptionalString(value) {
    if (value === undefined) {
        return { provided: false, value: null };
    }
    if (value === null) {
        return { provided: true, value: null };
    }
    if (typeof value !== "string") {
        return { provided: true, invalid: true };
    }
    const trimmed = value.trim();
    return { provided: true, value: trimmed.length > 0 ? trimmed : null };
}

async function resolveOptionalUser(req) {
    const authorization = req.get("Authorization") ?? "";
    const match = /^Bearer\s+(\S+)$/i.exec(authorization);
    if (!match) {
        return { status: "anonymous", user: null };
    }

    let payload;
    try {
        payload = jwt.verify(match[1], process.env.JWT_SECRET, {
            algorithms: ["HS256"]
        });
    } catch {
        return { status: "invalid_token", user: null };
    }

    if (!isValidBigIntId(payload?.sub)) {
        return { status: "invalid_token", user: null };
    }

    const { rows: [user] } = await pool.query(
        "SELECT id, full_name, email, role, is_active FROM users WHERE id = $1",
        [payload.sub]
    );

    if (!user) {
        return { status: "invalid_token", user: null };
    }

    if (!user.is_active) {
        return { status: "inactive", user: null };
    }

    return { status: "authenticated", user };
}

function parseIntInRange(value, { min, max }) {
    if (typeof value === "number") {
        if (!Number.isInteger(value) || value < min || value > max) {
            return null;
        }
        return value;
    }
    if (typeof value === "string" && /^\d+$/.test(value.trim())) {
        const parsed = Number(value.trim());
        if (Number.isSafeInteger(parsed) && parsed >= min && parsed <= max) {
            return parsed;
        }
    }
    return null;
}

function formatDocumentResource(doc) {
    return {
        id: doc.id,
        lesson_id: doc.lesson_id,
        title: doc.file_name,
        type: "pdf",
        url: doc.storage_path,
        file_size: doc.file_size !== null ? Number(doc.file_size) : null,
        duration_seconds: null,
        created_at: doc.created_at
    };
}

function formatVideoResource(video) {
    return {
        id: video.id,
        lesson_id: video.lesson_id,
        title: video.title,
        type: "video",
        url: video.video_url ?? video.storage_path,
        file_size: null,
        duration_seconds: video.duration_seconds !== null ? Number(video.duration_seconds) : null,
        created_at: video.created_at
    };
}

async function fetchLessonResources(lessonIds) {
    if (!lessonIds || lessonIds.length === 0) {
        return { docsByLesson: new Map(), videosByLesson: new Map() };
    }

    const [{ rows: docs }, { rows: videos }] = await Promise.all([
        pool.query(
            `SELECT id, lesson_id, file_name, storage_path, file_size, created_at
             FROM documents
             WHERE lesson_id = ANY($1::bigint[])
             ORDER BY created_at ASC, id ASC`,
            [lessonIds]
        ),
        pool.query(
            `SELECT id, lesson_id, title, storage_path, video_url, duration_seconds, created_at
             FROM videos
             WHERE lesson_id = ANY($1::bigint[])
             ORDER BY created_at ASC, id ASC`,
            [lessonIds]
        )
    ]);

    const docsByLesson = new Map();
    for (const doc of docs) {
        const key = String(doc.lesson_id);
        if (!docsByLesson.has(key)) docsByLesson.set(key, []);
        docsByLesson.get(key).push(doc);
    }

    const videosByLesson = new Map();
    for (const video of videos) {
        const key = String(video.lesson_id);
        if (!videosByLesson.has(key)) videosByLesson.set(key, []);
        videosByLesson.get(key).push(video);
    }

    return { docsByLesson, videosByLesson };
}

async function fetchLessonsWithResources(courseId) {
    const { rows: lessons } = await pool.query(
        `SELECT id, course_id, title, content, order_number, created_at, updated_at
         FROM lessons
         WHERE course_id = $1
         ORDER BY order_number ASC, id ASC`,
        [courseId]
    );

    const lessonIds = lessons.map((l) => l.id);
    const { docsByLesson, videosByLesson } = await fetchLessonResources(lessonIds);

    return lessons.map((lesson) => {
        const key = String(lesson.id);
        const documents = docsByLesson.get(key) ?? [];
        const videos = videosByLesson.get(key) ?? [];
        const resources = [
            ...documents.map(formatDocumentResource),
            ...videos.map(formatVideoResource)
        ].sort((a, b) => new Date(a.created_at) - new Date(b.created_at));

        return {
            ...lesson,
            documents,
            videos,
            resources
        };
    });
}

module.exports = {
    isValidBigIntId,
    validateIdParam,
    isValidHttpUrl,
    normalizeOptionalString,
    resolveOptionalUser,
    parseIntInRange,
    formatDocumentResource,
    formatVideoResource,
    fetchLessonResources,
    fetchLessonsWithResources
};

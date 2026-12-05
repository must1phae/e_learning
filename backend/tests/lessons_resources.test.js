const test = require("node:test");
const assert = require("node:assert/strict");
const http = require("node:http");
const bcrypt = require("bcrypt");

const app = require("../server");
const pool = require("../src/config/database");

let server;
let baseUrl;
let teacherAToken;
let teacherBToken;
let studentToken;
const createdUserIds = [];
const createdCourseIds = [];

async function apiRequest(method, path, body, token) {
    const headers = {};
    if (body !== undefined) {
        headers["Content-Type"] = "application/json";
    }
    if (token) {
        headers["Authorization"] = `Bearer ${token}`;
    }
    const response = await fetch(`${baseUrl}${path}`, {
        method,
        headers,
        body: body !== undefined ? JSON.stringify(body) : undefined
    });
    const text = await response.text();
    let json = null;
    try {
        json = JSON.parse(text);
    } catch {
        json = null;
    }
    return { status: response.status, json, text };
}

async function createAndLoginUser(fullName, role) {
    const email = `test_lr_${role}_${Date.now()}_${Math.random().toString(16).slice(2)}@elearning.local`;
    const password = "Password123!";
    const passwordHash = await bcrypt.hash(password, 10);
    const { rows: [user] } = await pool.query(
        `INSERT INTO users (full_name, email, password_hash, role)
         VALUES ($1, $2, $3, $4)
         RETURNING id, full_name, email, role`,
        [fullName, email, passwordHash, role]
    );
    createdUserIds.push(user.id);

    const loginRes = await apiRequest("POST", "/api/auth/login", { email, password });
    assert.equal(loginRes.status, 200);
    return { user, token: loginRes.json.token };
}

test.before(async () => {
    server = http.createServer(app);
    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    const { port } = server.address();
    baseUrl = `http://127.0.0.1:${port}`;

    teacherAToken = (await createAndLoginUser("Professeur Contenu A", "teacher")).token;
    teacherBToken = (await createAndLoginUser("Professeur Contenu B", "teacher")).token;
    studentToken = (await createAndLoginUser("Etudiant Contenu", "student")).token;
});

test.after(async () => {
    if (createdCourseIds.length > 0) {
        await pool.query("DELETE FROM courses WHERE id = ANY($1::bigint[])", [createdCourseIds]);
    }
    if (createdUserIds.length > 0) {
        await pool.query("DELETE FROM users WHERE id = ANY($1::bigint[])", [createdUserIds]);
    }
    await pool.end();
    await new Promise((resolve) => server.close(resolve));
});

test("Lessons & PDF/Video resources full workflow with ownership, validation, and cascade delete", async () => {
    // Teacher A creates a course
    const courseRes = await apiRequest(
        "POST",
        "/api/courses",
        { title: "Bases de Données PostgreSQL", description: "SQL avancé" },
        teacherAToken
    );
    assert.equal(courseRes.status, 201);
    const courseId = courseRes.json.course.id;
    createdCourseIds.push(courseId);

    // Unauthenticated & student cannot create lesson
    assert.equal((await apiRequest("POST", `/api/courses/${courseId}/lessons`, { title: "L0" })).status, 401);
    assert.equal((await apiRequest("POST", `/api/courses/${courseId}/lessons`, { title: "L0" }, studentToken)).status, 403);

    // Teacher B cannot create lesson on Teacher A's course
    assert.equal((await apiRequest("POST", `/api/courses/${courseId}/lessons`, { title: "Hack" }, teacherBToken)).status, 403);

    // Teacher A creates 2 lessons with auto-incremented order_number (TEST 5)
    const l1Res = await apiRequest(
        "POST",
        `/api/courses/${courseId}/lessons`,
        { title: "Introduction SQL", content: "Tables et contraintes" },
        teacherAToken
    );
    assert.equal(l1Res.status, 201);
    assert.equal(l1Res.json.lesson.order_number, 1);
    const lesson1Id = l1Res.json.lesson.id;

    const l2Res = await apiRequest(
        "POST",
        `/api/courses/${courseId}/lessons`,
        { title: "Jointures et Index", content: "INNER JOIN et B-Tree" },
        teacherAToken
    );
    assert.equal(l2Res.status, 201);
    assert.equal(l2Res.json.lesson.order_number, 2);
    const lesson2Id = l2Res.json.lesson.id;

    // Duplicate order_number returns 409
    const dupOrderRes = await apiRequest(
        "POST",
        `/api/courses/${courseId}/lessons`,
        { title: "Doublon", order_number: 1 },
        teacherAToken
    );
    assert.equal(dupOrderRes.status, 409);

    // Teacher B cannot edit or delete Teacher A's lesson
    assert.equal((await apiRequest("PUT", `/api/lessons/${lesson1Id}`, { title: "Hack" }, teacherBToken)).status, 403);
    assert.equal((await apiRequest("DELETE", `/api/lessons/${lesson1Id}`, undefined, teacherBToken)).status, 403);

    // Teacher A updates lesson 1
    const editLesson = await apiRequest(
        "PUT",
        `/api/lessons/${lesson1Id}`,
        { title: "Introduction PostgreSQL", content: "Clés primaires et étrangères" },
        teacherAToken
    );
    assert.equal(editLesson.status, 200);
    assert.equal(editLesson.json.lesson.title, "Introduction PostgreSQL");

    // Validation on resources: invalid URL and invalid type -> 400
    const badType = await apiRequest(
        "POST",
        `/api/lessons/${lesson1Id}/resources`,
        { title: "Doc", type: "audio", url: "https://example.com/a.mp3" },
        teacherAToken
    );
    assert.equal(badType.status, 400);

    const badUrl = await apiRequest(
        "POST",
        `/api/lessons/${lesson1Id}/resources`,
        { title: "Doc", type: "pdf", url: "not-a-url" },
        teacherAToken
    );
    assert.equal(badUrl.status, 400);

    // Teacher B cannot add resource to Teacher A's lesson
    const resByB = await apiRequest(
        "POST",
        `/api/lessons/${lesson1Id}/resources`,
        { title: "Hack PDF", type: "pdf", url: "https://example.com/hack.pdf" },
        teacherBToken
    );
    assert.equal(resByB.status, 403);

    // Teacher A adds PDF & Video URLs to lesson 1 (TEST 6)
    const pdfRes = await apiRequest(
        "POST",
        `/api/lessons/${lesson1Id}/resources`,
        {
            title: "Support de cours SQL.pdf",
            type: "pdf",
            url: "https://example.com/sql-intro.pdf",
            file_size: 204800
        },
        teacherAToken
    );
    assert.equal(pdfRes.status, 201);
    assert.equal(pdfRes.json.resource.type, "pdf");
    assert.equal(pdfRes.json.resource.url, "https://example.com/sql-intro.pdf");
    const pdfId = pdfRes.json.document.id;

    const videoRes = await apiRequest(
        "POST",
        `/api/lessons/${lesson1Id}/resources`,
        {
            title: "Vidéo Introduction PostgreSQL",
            type: "video",
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            duration_seconds: 420
        },
        teacherAToken
    );
    assert.equal(videoRes.status, 201);
    assert.equal(videoRes.json.resource.type, "video");
    assert.equal(videoRes.json.video.storage_path, null);
    assert.equal(videoRes.json.video.video_url, "https://www.youtube.com/watch?v=dQw4w9WgXcQ");
    const videoId = videoRes.json.video.id;

    // Teacher B cannot delete Teacher A's PDF or Video
    assert.equal((await apiRequest("DELETE", `/api/documents/${pdfId}`, undefined, teacherBToken)).status, 403);
    assert.equal((await apiRequest("DELETE", `/api/videos/${videoId}`, undefined, teacherBToken)).status, 403);

    // Draft course lessons are hidden from public & student (404 / 403)
    assert.equal((await apiRequest("GET", `/api/courses/${courseId}/lessons`)).status, 404);
    assert.equal((await apiRequest("GET", `/api/courses/${courseId}/lessons`, undefined, studentToken)).status, 403);

    // Publish course -> now lessons & resources are visible publicly and to students
    assert.equal((await apiRequest("PATCH", `/api/courses/${courseId}/publish`, undefined, teacherAToken)).status, 200);

    const publicLessons = await apiRequest("GET", `/api/courses/${courseId}/lessons`);
    assert.equal(publicLessons.status, 200);
    assert.equal(publicLessons.json.lessons.length, 2);
    assert.equal(publicLessons.json.lessons[0].documents.length, 1);
    assert.equal(publicLessons.json.lessons[0].videos.length, 1);
    assert.equal(publicLessons.json.lessons[0].resources.length, 2);

    // Delete lesson 2
    assert.equal((await apiRequest("DELETE", `/api/lessons/${lesson2Id}`, undefined, teacherAToken)).status, 200);

    // Verify course detail reflects updated lesson count = 1
    const detailAfter = await apiRequest("GET", `/api/courses/${courseId}`);
    assert.equal(detailAfter.status, 200);
    assert.equal(detailAfter.json.course.lesson_count, 1);
    assert.equal(detailAfter.json.course.lessons.length, 1);

    // Delete entire course -> cascades lessons, documents, and videos in PostgreSQL (TEST 8)
    assert.equal((await apiRequest("DELETE", `/api/courses/${courseId}`, undefined, teacherAToken)).status, 200);

    const { rowCount: remainingDocs } = await pool.query("SELECT id FROM documents WHERE id = $1", [pdfId]);
    const { rowCount: remainingVids } = await pool.query("SELECT id FROM videos WHERE id = $1", [videoId]);
    assert.equal(remainingDocs, 0);
    assert.equal(remainingVids, 0);
});

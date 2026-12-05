const test = require("node:test");
const assert = require("node:assert/strict");
const http = require("node:http");
const bcrypt = require("bcrypt");

const app = require("../server");
const pool = require("../src/config/database");

let server;
let baseUrl;
let teacherA;
let teacherB;
let student;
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
    const email = `test_${role}_${Date.now()}_${Math.random().toString(16).slice(2)}@elearning.local`;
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

    const a = await createAndLoginUser("Professeur A", "teacher");
    teacherA = a.user;
    teacherAToken = a.token;

    const b = await createAndLoginUser("Professeur B", "teacher");
    teacherB = b.user;
    teacherBToken = b.token;

    const s = await createAndLoginUser("Etudiant Test", "student");
    student = s.user;
    studentToken = s.token;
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

test("Unauthenticated user cannot create or modify a course (401)", async () => {
    const createRes = await apiRequest("POST", "/api/courses", { title: "Cours sans auth" });
    assert.equal(createRes.status, 401);

    const updateRes = await apiRequest("PUT", "/api/courses/1", { title: "Modif sans auth" });
    assert.equal(updateRes.status, 401);

    const pubRes = await apiRequest("PATCH", "/api/courses/1/publish");
    assert.equal(pubRes.status, 401);

    const delRes = await apiRequest("DELETE", "/api/courses/1");
    assert.equal(delRes.status, 401);
});

test("Student cannot access teacher-only course management routes (403)", async () => {
    const mineRes = await apiRequest("GET", "/api/courses/mine", undefined, studentToken);
    assert.equal(mineRes.status, 403);

    const createRes = await apiRequest("POST", "/api/courses", { title: "Cours étudiant" }, studentToken);
    assert.equal(createRes.status, 403);
});

test("Course validation rejects invalid title and invalid image URL (400)", async () => {
    const emptyTitle = await apiRequest("POST", "/api/courses", { title: "   " }, teacherAToken);
    assert.equal(emptyTitle.status, 400);

    const badImg = await apiRequest(
        "POST",
        "/api/courses",
        { title: "Cours Valide", image_path: "ftp://bad-scheme.local/img.png" },
        teacherAToken
    );
    assert.equal(badImg.status, 400);

    const badId = await apiRequest("GET", "/api/courses/abc");
    assert.equal(badId.status, 400);
});

test("Teacher lifecycle: create draft -> hidden from public -> edit -> ownership 403 -> publish -> public catalogue -> delete", async () => {
    // 1. Create draft course
    const createRes = await apiRequest(
        "POST",
        "/api/courses",
        {
            title: "Architecture Flutter & API",
            description: "Cours complet sur Flutter et Express",
            image_path: "https://example.com/flutter-course.png"
        },
        teacherAToken
    );
    assert.equal(createRes.status, 201);
    assert.equal(createRes.json.course.status, "draft");
    assert.equal(String(createRes.json.course.teacher_id), String(teacherA.id));
    const courseId = createRes.json.course.id;
    createdCourseIds.push(courseId);

    // 2. Teacher A sees it in /mine
    const mineRes = await apiRequest("GET", "/api/courses/mine", undefined, teacherAToken);
    assert.equal(mineRes.status, 200);
    assert.ok(mineRes.json.courses.some((c) => String(c.id) === String(courseId)));

    // 3. Unpublished course is NOT in public catalogue (TEST 11)
    const publicBefore = await apiRequest("GET", "/api/courses");
    assert.equal(publicBefore.status, 200);
    assert.equal(publicBefore.json.courses.some((c) => String(c.id) === String(courseId)), false);

    // 4. Public cannot view draft detail (404) and Teacher B gets 403
    const publicDetailDraft = await apiRequest("GET", `/api/courses/${courseId}`);
    assert.equal(publicDetailDraft.status, 404);

    const teacherBDetailDraft = await apiRequest("GET", `/api/courses/${courseId}`, undefined, teacherBToken);
    assert.equal(teacherBDetailDraft.status, 403);

    // 5. Teacher B cannot edit, publish, or delete Teacher A's course (TEST 9)
    const editByB = await apiRequest("PUT", `/api/courses/${courseId}`, { title: "Hack" }, teacherBToken);
    assert.equal(editByB.status, 403);

    const pubByB = await apiRequest("PATCH", `/api/courses/${courseId}/publish`, undefined, teacherBToken);
    assert.equal(pubByB.status, 403);

    const delByB = await apiRequest("DELETE", `/api/courses/${courseId}`, undefined, teacherBToken);
    assert.equal(delByB.status, 403);

    // 6. Teacher A edits the course (TEST 3)
    const updateRes = await apiRequest(
        "PUT",
        `/api/courses/${courseId}`,
        { title: "Architecture Flutter & PostgreSQL", description: "Version mise à jour" },
        teacherAToken
    );
    assert.equal(updateRes.status, 200);
    assert.equal(updateRes.json.course.title, "Architecture Flutter & PostgreSQL");

    // 7. Teacher A publishes the course (TEST 4)
    const pubRes = await apiRequest("PATCH", `/api/courses/${courseId}/publish`, undefined, teacherAToken);
    assert.equal(pubRes.status, 200);
    assert.equal(pubRes.json.course.status, "published");

    // 8. Public catalogue returns the published course & supports search (TEST 12)
    const publicAfter = await apiRequest("GET", "/api/courses?search=PostgreSQL");
    assert.equal(publicAfter.status, 200);
    const found = publicAfter.json.courses.find((c) => String(c.id) === String(courseId));
    assert.ok(found);
    assert.equal(found.teacher_name, teacherA.full_name);
    assert.equal(found.lesson_count, 0);

    // 9. Teacher A deletes the course (TEST 8)
    const delRes = await apiRequest("DELETE", `/api/courses/${courseId}`, undefined, teacherAToken);
    assert.equal(delRes.status, 200);

    const afterDelete = await apiRequest("GET", `/api/courses/${courseId}`);
    assert.equal(afterDelete.status, 404);
});

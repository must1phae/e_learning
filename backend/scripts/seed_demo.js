require("dotenv").config();
const bcrypt = require("bcrypt");
const pool = require("../src/config/database");

async function upsertUser({ fullName, email, password, role }) {
    const existing = await pool.query(
        "SELECT id, full_name, email, role FROM users WHERE LOWER(email) = LOWER($1)",
        [email]
    );
    if (existing.rowCount > 0) {
        return existing.rows[0];
    }
    const passwordHash = await bcrypt.hash(password, 12);
    const { rows: [user] } = await pool.query(
        `INSERT INTO users (full_name, email, password_hash, role)
         VALUES ($1, $2, $3, $4)
         RETURNING id, full_name, email, role`,
        [fullName, email.toLowerCase(), passwordHash, role]
    );
    return user;
}

async function main() {
    const teacher = await upsertUser({
        fullName: "Prof. Mohammed Ikkane",
        email: "teacher@elearning.local",
        password: "Password123!",
        role: "teacher"
    });

    const student = await upsertUser({
        fullName: "Etudiant Demo",
        email: "student@elearning.local",
        password: "Password123!",
        role: "student"
    });

    const admin = await upsertUser({
        fullName: "Admin Demo",
        email: "admin@elearning.local",
        password: "Password123!",
        role: "admin"
    });

    console.log("Comptes de démonstration prêts :");
    console.log(`- Enseignant : ${teacher.email} (mot de passe: Password123!)`);
    console.log(`- Étudiant   : ${student.email} (mot de passe: Password123!)`);
    console.log(`- Admin      : ${admin.email} (mot de passe: Password123!)`);

    const existingCourse = await pool.query(
        "SELECT id FROM courses WHERE teacher_id = $1 AND title = $2",
        [teacher.id, "Développement Mobile Flutter & API"]
    );

    if (existingCourse.rowCount === 0) {
        const { rows: [course] } = await pool.query(
            `INSERT INTO courses (teacher_id, title, description, status)
             VALUES ($1, $2, $3, 'published')
             RETURNING id`,
            [
                teacher.id,
                "Développement Mobile Flutter & API",
                "Cours de démonstration publié avec leçon, PDF et vidéo."
            ]
        );

        const { rows: [lesson] } = await pool.query(
            `INSERT INTO lessons (course_id, title, content, order_number)
             VALUES ($1, $2, $3, 1)
             RETURNING id`,
            [
                course.id,
                "Prise en main de Flutter et HTTP",
                "Découverte des widgets StatefulWidget et des appels REST."
            ]
        );

        await pool.query(
            `INSERT INTO documents (lesson_id, file_name, storage_path)
             VALUES ($1, $2, $3)`,
            [
                lesson.id,
                "Support Flutter HTTP.pdf",
                "https://docs.flutter.dev/get-started/codelab"
            ]
        );

        await pool.query(
            `INSERT INTO videos (lesson_id, title, storage_path, video_url, duration_seconds)
             VALUES ($1, $2, NULL, $3, $4)`,
            [
                lesson.id,
                "Présentation Flutter",
                "https://www.youtube.com/watch?v=fq4N0hgOWzU",
                300
            ]
        );

        console.log(`Cours de démonstration créé (id=${course.id}).`);
    } else {
        console.log("Cours de démonstration déjà présent.");
    }

    await pool.end();
}

main().catch((error) => {
    console.error("Erreur lors du seed :", error);
    process.exit(1);
});

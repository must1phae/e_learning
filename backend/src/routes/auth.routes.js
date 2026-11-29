const express = require("express");
const bcrypt = require("bcrypt");
const pool = require("../config/database");
const jwt = require("jsonwebtoken");
const router = express.Router();
//----------------------- register
router.post("/register", async (req, res) => {
    const { full_name, email, password } = req.body ?? {};

    if (
        typeof full_name !== "string" ||
        typeof email !== "string" ||
        typeof password !== "string"
    ) {
        return res.status(400).json({
            message: "Le nom complet, l'email et le mot de passe sont obligatoires."
        });
    }

    const fullName = full_name.trim();
    const normalizedEmail = email.trim().toLowerCase();

    if (fullName.length === 0 || fullName.length > 100) {
        return res.status(400).json({
            message: "Le nom complet doit contenir entre 1 et 100 caractères."
        });
    }

    if (
        normalizedEmail.length > 150 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)
    ) {
        return res.status(400).json({
            message: "L'adresse email est invalide."
        });
    }

    if (password.length < 8 || Buffer.byteLength(password, "utf8") > 72) {
        return res.status(400).json({
            message: "Le mot de passe doit contenir au moins 8 caractères et au maximum 72 octets."
        });
    }

    try {
        const passwordHash = await bcrypt.hash(password, 12);

        const result = await pool.query(
            `INSERT INTO users (full_name, email, password_hash)
             VALUES ($1, $2, $3)
             ON CONFLICT (LOWER(email)) DO NOTHING
             RETURNING id, full_name, email, role, is_active`,
            [fullName, normalizedEmail, passwordHash]
        );

        if (result.rowCount === 0) {
            return res.status(409).json({
                message: "Cette adresse email est déjà utilisée."
            });
        }

        return res.status(201).json({
            message: "Compte créé avec succès.",
            user: result.rows[0]
        });
    } catch (error) {
        console.error("Erreur lors de l'inscription :", error.code ?? error.name);

        return res.status(500).json({
            message: "Impossible de créer le compte."
        });
    }
});



//------------------login
router.post("/login", async (req, res) => {
    const { email, password } = req.body ?? {};

    if (
        typeof email !== "string" ||
        !email.trim() ||
        typeof password !== "string" ||
        !password ||
        Buffer.byteLength(password, "utf8") > 72
    ) {
        return res.status(400).json({
            message: "Saisis un email et un mot de passe valides."
        });
    }

    const normalizedEmail = email.trim().toLowerCase();

    try {
        const result = await pool.query(
            `SELECT id, full_name, email, role, is_active, password_hash
             FROM users
             WHERE LOWER(email) = $1`,
            [normalizedEmail]
        );

        const account = result.rows[0];

        if (!account || !(await bcrypt.compare(password, account.password_hash))) {
            return res.status(401).json({
                message: "Email ou mot de passe incorrect."
            });
        }

        if (!account.is_active) {
            return res.status(403).json({
                message: "Ce compte est désactivé."
            });
        }

        const token = jwt.sign({}, process.env.JWT_SECRET, {
            algorithm: "HS256",
            subject: String(account.id),
            expiresIn: "1h"
        });

        return res.status(200).json({
            message: "Connexion réussie.",
            token,
            user: {
                id: account.id,
                full_name: account.full_name,
                email: account.email,
                role: account.role
            }
        });
    } catch (error) {
        console.error("Erreur de connexion :", error.code ?? error.message);

        return res.status(500).json({
            message: "Impossible de se connecter."
        });
    }
});

function requireAuth(req, res, next) {
    const authorization = req.get("Authorization") ?? "";
    const match = /^Bearer\s+(\S+)$/i.exec(authorization);

    if (!match) {
        return res.status(401).json({
            message: "Jeton d'accès requis."
        });
    }

    try {
        const payload = jwt.verify(match[1], process.env.JWT_SECRET, {
            algorithms: ["HS256"]
        });

        if (typeof payload.sub !== "string" || !/^[1-9]\d*$/.test(payload.sub)) {
            return res.status(401).json({
                message: "Jeton invalide."
            });
        }

        req.userId = payload.sub;
    } catch {
        return res.status(401).json({
            message: "Jeton invalide ou expiré."
        });
    }

    next();
}
//recuperer le cles JWT pour acceder au profile
router.get("/me", requireAuth, async (req, res) => {
    try {
        const result = await pool.query(
            `SELECT id, full_name, email, role, is_active
             FROM users
             WHERE id = $1`,
            [req.userId]
        );

        const user = result.rows[0];

        if (!user) {
            return res.status(401).json({
                message: "Compte introuvable."
            });
        }

        if (!user.is_active) {
            return res.status(403).json({
                message: "Ce compte est désactivé."
            });
        }

        return res.json({ user });
    } catch (error) {
        console.error("Erreur de lecture du profil :", error.code ?? error.name);

        return res.status(500).json({
            message: "Impossible de récupérer le profil."
        });
    }
});
module.exports = router;
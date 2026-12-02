const express = require("express");
const pool = require("../config/database");
const requireAuth = require("../middlewares/requireAuth");

const router = express.Router();

router.get("/users", requireAuth, async (req, res) => {
    if (req.user.role !== "admin") {
        return res.status(403).json({ message: "Accès réservé aux administrateurs." });
    }

    try {
        const { rows } = await pool.query(
            "SELECT id, full_name, email, role, is_active FROM users ORDER BY id"
        );
        return res.json({ users: rows });
    } catch (error) {
        console.error("Erreur de lecture des comptes :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de récupérer les comptes." });
    }
});

module.exports = router;

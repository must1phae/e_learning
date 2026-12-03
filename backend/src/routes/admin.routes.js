const express = require("express");
const pool = require("../config/database");
const requireAuth = require("../middlewares/requireAuth");

const router = express.Router();

function requireAdmin(req, res, next) {
    if (req.user.role !== "admin") {
        return res.status(403).json({ message: "Accès réservé aux administrateurs." });
    }
    next();
}

router.get("/users", requireAuth, requireAdmin, async (req, res) => {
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

function validateAccountId(req, res, next) {
    const { id } = req.params;
    if (!/^[1-9]\d{0,18}$/.test(id) || BigInt(id) > 9223372036854775807n) {
        return res.status(400).json({ message: "Identifiant de compte invalide." });
    }
    next();
}

function setAccountActive(isActive) {
    return async (req, res) => {
        const { id } = req.params;
        if (!isActive && id === String(req.user.id)) {
            return res.status(403).json({ message: "Tu ne peux pas désactiver ton propre compte." });
        }

        try {
            const { rows: [user] } = await pool.query(
                `UPDATE users SET is_active = $2 WHERE id = $1
                 RETURNING id, full_name, email, role, is_active`,
                [id, isActive]
            );
            if (!user) {
                return res.status(404).json({ message: "Compte introuvable." });
            }
            return res.json({ user });
        } catch (error) {
            console.error("Erreur de mise à jour du statut :", error.code ?? error.name);
            return res.status(500).json({ message: "Impossible de modifier le statut du compte." });
        }
    };
}

router.patch("/users/:id/deactivate", requireAuth, requireAdmin, validateAccountId, setAccountActive(false));
router.patch("/users/:id/reactivate", requireAuth, requireAdmin, validateAccountId, setAccountActive(true));

router.delete("/users/:id", requireAuth, requireAdmin, validateAccountId, async (req, res) => {
    const { id } = req.params;
    if (id === String(req.user.id)) {
        return res.status(403).json({ message: "Tu ne peux pas supprimer ton propre compte." });
    }

    try {
        const { rowCount } = await pool.query("DELETE FROM users WHERE id = $1", [id]);
        if (rowCount === 0) {
            return res.status(404).json({ message: "Compte introuvable." });
        }
        return res.status(204).end();
    } catch (error) {
        if (error.code === "23503") {
            return res.status(409).json({
                message: "Ce compte possède des données liées. Tu peux le désactiver."
            });
        }
        console.error("Erreur de suppression du compte :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de supprimer le compte." });
    }
});

module.exports = router;

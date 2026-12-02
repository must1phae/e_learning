const jwt = require("jsonwebtoken");
const pool = require("../config/database");

async function requireAuth(req, res, next) {
    const authorization = req.get("Authorization") ?? "";
    const match = /^Bearer\s+(\S+)$/i.exec(authorization);

    if (!match) {
        return res.status(401).json({ message: "Jeton d'accès requis." });
    }

    let payload;
    try {
        payload = jwt.verify(match[1], process.env.JWT_SECRET, {
            algorithms: ["HS256"]
        });
    } catch {
        return res.status(401).json({ message: "Jeton invalide ou expiré." });
    }

    if (typeof payload?.sub !== "string" || !/^[1-9]\d{0,18}$/.test(payload.sub) ||
        BigInt(payload.sub) > 9223372036854775807n) {
        return res.status(401).json({ message: "Jeton invalide." });
    }

    try {
        const { rows: [user] } = await pool.query(
            "SELECT id, full_name, email, role, is_active FROM users WHERE id = $1",
            [payload.sub]
        );

        if (!user) {
            return res.status(401).json({ message: "Compte introuvable." });
        }

        if (!user.is_active) {
            return res.status(403).json({ message: "Ce compte est désactivé." });
        }

        req.user = user;
    } catch (error) {
        console.error("Erreur de lecture de la session :", error.code ?? error.name);
        return res.status(500).json({ message: "Impossible de vérifier la session." });
    }

    next();
}

module.exports = requireAuth;

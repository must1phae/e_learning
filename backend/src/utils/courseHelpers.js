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

module.exports = {
    isValidBigIntId,
    validateIdParam,
    isValidHttpUrl,
    normalizeOptionalString,
    resolveOptionalUser
};

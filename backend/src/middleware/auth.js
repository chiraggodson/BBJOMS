const crypto = require('node:crypto');
const { pool } = require('../db');

function digest(token) { return crypto.createHash('sha256').update(token).digest('hex'); }

async function authenticate(req, res, next) {
  try {
    const authorization = String(req.headers.authorization || '');
    const match = authorization.match(/^Bearer\s+(.+)$/i);
    if (!match) return res.status(401).json({ success: false, error: 'Please sign in to continue.' });
    const result = await pool.query(`
      SELECT s.id AS session_id,s.financial_year_id,fy.is_closed,
        u.id AS user_id,u.company_id,u.username,u.display_name,
        COALESCE(array_agg(DISTINCT r.name) FILTER(WHERE r.id IS NOT NULL),ARRAY[]::text[]) AS roles
      FROM core.user_sessions s
      JOIN core.users u ON u.id=s.user_id
      LEFT JOIN core.financial_years fy ON fy.id=s.financial_year_id AND fy.company_id=u.company_id
      LEFT JOIN core.user_roles ur ON ur.user_id=u.id
      LEFT JOIN core.roles r ON r.id=ur.role_id
      WHERE s.token_hash=$1 AND s.expires_at>NOW() AND u.is_active=TRUE
      GROUP BY s.id,fy.is_closed,u.id
    `, [digest(match[1])]);
    if (!result.rows.length) return res.status(401).json({ success: false, error: 'Your session has expired. Please sign in again.' });
    const row = result.rows[0];
    req.sessionId = row.session_id;
    req.financialYearId = row.financial_year_id;
    req.financialYearClosed = row.is_closed;
    req.user = {
      id: row.user_id, companyId: row.company_id, username: row.username,
      displayName: row.display_name, roles: row.roles,
    };
    const baseUrl = String(req.baseUrl || '');
    const isAuthRoute = baseUrl.endsWith('/auth');
    const isAdminRoute = baseUrl.endsWith('/admin');
    if (!isAuthRoute && !isAdminRoute) {
      if (!req.financialYearId) return res.status(428).json({ success: false, error: 'Select a financial year to continue.' });
      if (req.method !== 'GET' && req.method !== 'HEAD' && req.financialYearClosed) {
        return res.status(409).json({ success: false, error: 'This financial year is closed. Select an open year to make changes.' });
      }
      const roles = row.roles.map(role => role.toLowerCase());
      if (!roles.includes('administrator') && !roles.includes('manager')) {
        const canWrite =
          (roles.includes('production') && (/^\/jobs\/[^/]+\/production\/?$/.test(req.path) || /^\/jobs\/production-batch\/?$/.test(req.path) || (/^\/samplings\/?$/.test(req.path) || /^\/samplings\/[^/]+\/production\/?$/.test(req.path)))) ||
          (roles.includes('inventory') && (/^\/yarn-receipts(?:\/|$)/.test(req.path) || /^\/job-materials(?:\/|$)/.test(req.path))) ||
          (roles.includes('dispatch') && /^\/dispatch(?:\/|$)/.test(req.path)) ||
          /^\/tasks(?:\/|$)/.test(req.path);
        if (req.method !== 'GET' && req.method !== 'HEAD' && !canWrite) {
          return res.status(403).json({ success: false, error: 'Your role does not allow this change.' });
        }
      }
    }
    next();
  } catch (error) {
    console.error('Authentication middleware failed:', error.message);
    res.status(503).json({ success: false, error: 'Authentication service is unavailable.' });
  }
}

function requireAdmin(req, res, next) {
  const roles = (req.user?.roles || []).map(role => role.toLowerCase());
  if (roles.includes('administrator')) return next();
  return res.status(403).json({ success: false, error: 'Administrator access is required.' });
}

module.exports = { authenticate, requireAdmin };

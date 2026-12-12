const express = require('express');
const crypto = require('node:crypto');
const { promisify } = require('node:util');
const { pool } = require('../db');
const { COMPANY_ID } = require('../config');
const { authenticate, requireAdmin } = require('../middleware/auth');

const router = express.Router();
const adminRouter = express.Router();
const scrypt = promisify(crypto.scrypt);
const SESSION_HOURS = 12;

function clean(value) { return value == null ? '' : String(value).trim(); }
function tokenHash(token) { return crypto.createHash('sha256').update(token).digest('hex'); }
function passwordHash(password, salt = crypto.randomBytes(16).toString('hex')) {
  const hash = crypto.scryptSync(password, salt, 64, { N: 16384, r: 8, p: 1, maxmem: 64 * 1024 * 1024 });
  return `$scrypt$16384$8$1$${salt}$${hash.toString('hex')}`;
}
async function verifyPassword(password, stored) {
  const parts = String(stored || '').split('$');
  if (parts.length !== 7 || parts[1] !== 'scrypt') return false;
  const [, , n, r, p, salt, expectedHex] = parts;
  try {
    const expected = Buffer.from(expectedHex, 'hex');
    const actual = await scrypt(password, salt, expected.length, {
      N: Number(n), r: Number(r), p: Number(p), maxmem: 64 * 1024 * 1024,
    });
    return expected.length === actual.length && crypto.timingSafeEqual(expected, actual);
  } catch (_) { return false; }
}
async function yearsForCompany(companyId) {
  const result = await pool.query(`
    SELECT id, code, name, start_date, end_date, is_current, is_closed
    FROM core.financial_years WHERE company_id=$1 ORDER BY start_date DESC
  `, [companyId]);
  return result.rows;
}

router.get('/setup-status', async (_req, res) => {
  try {
    const result = await pool.query(`
      SELECT COUNT(DISTINCT u.id)::int AS count FROM core.users u
      JOIN core.user_roles ur ON ur.user_id=u.id JOIN core.roles r ON r.id=ur.role_id
      WHERE u.company_id=$1 AND u.is_active=TRUE AND r.name='Administrator'
    `, [COMPANY_ID]);
    res.json({ success: true, needsAdminSetup: result.rows[0].count === 0 });
  } catch (error) {
    console.error('Auth setup status failed:', error.message);
    res.status(503).json({ success: false, error: 'Authentication is not set up. Apply database migrations first.' });
  }
});

router.post('/login', async (req, res) => {
  try {
    const username = clean(req.body?.username).toLowerCase();
    const password = String(req.body?.password || '');
    if (!username || !password) return res.status(400).json({ success: false, error: 'Enter your username and password.' });
    const result = await pool.query(`
      SELECT u.id,u.username,u.display_name,u.password_hash,u.is_active,
        COALESCE(array_agg(DISTINCT r.name) FILTER (WHERE r.id IS NOT NULL),ARRAY[]::text[]) AS roles
      FROM core.users u
      LEFT JOIN core.user_roles ur ON ur.user_id=u.id
      LEFT JOIN core.roles r ON r.id=ur.role_id
      WHERE u.company_id=$1 AND LOWER(u.username::text)=LOWER($2)
      GROUP BY u.id
    `, [COMPANY_ID, username]);
    if (!result.rows.length || !result.rows[0].is_active || !(await verifyPassword(password, result.rows[0].password_hash))) {
      return res.status(401).json({ success: false, error: 'Username or password is incorrect.' });
    }
    const user = result.rows[0];
    const token = crypto.randomBytes(32).toString('base64url');
    await pool.query(`
      INSERT INTO core.user_sessions(user_id,token_hash,expires_at)
      VALUES($1,$2,NOW()+($3::text || ' hours')::interval)
    `, [user.id, tokenHash(token), SESSION_HOURS]);
    await pool.query('UPDATE core.users SET last_login_at=NOW() WHERE id=$1', [user.id]);
    res.json({
      success: true,
      token,
      expiresInHours: SESSION_HOURS,
      user: { id: user.id, username: user.username, displayName: user.display_name, roles: user.roles },
      financialYears: await yearsForCompany(COMPANY_ID),
    });
  } catch (error) {
    console.error('Login failed:', error.message);
    res.status(503).json({ success: false, error: 'Login service is unavailable. Check that the authentication migration has been applied.' });
  }
});

router.get('/me', authenticate, async (req, res) => {
  res.json({ success: true, user: req.user, financialYearId: req.financialYearId });
});

router.post('/select-financial-year', authenticate, async (req, res) => {
  try {
    const financialYearId = clean(req.body?.financialYearId);
    const year = await pool.query(`
      SELECT id,code,name,start_date,end_date,is_current,is_closed
      FROM core.financial_years WHERE id=$1 AND company_id=$2
    `, [financialYearId, req.user.companyId]);
    if (!year.rows.length) return res.status(400).json({ success: false, error: 'Choose a financial year for this company.' });
    await pool.query('UPDATE core.user_sessions SET financial_year_id=$1 WHERE id=$2', [financialYearId, req.sessionId]);
    res.json({ success: true, financialYear: year.rows[0] });
  } catch (error) {
    console.error('Select financial year failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not select the financial year.' });
  }
});

router.post('/logout', authenticate, async (req, res) => {
  await pool.query('DELETE FROM core.user_sessions WHERE id=$1', [req.sessionId]);
  res.json({ success: true });
});

adminRouter.get('/users', authenticate, requireAdmin, async (_req, res) => {
  try {
    const result = await pool.query(`
      SELECT u.id,u.username,u.display_name,u.email,u.is_active,u.last_login_at,
        COALESCE(array_agg(DISTINCT r.name) FILTER(WHERE r.id IS NOT NULL),ARRAY[]::text[]) AS roles,
        (array_agg(DISTINCT r.id) FILTER(WHERE r.id IS NOT NULL))[1] AS role_id
      FROM core.users u
      LEFT JOIN core.user_roles ur ON ur.user_id=u.id
      LEFT JOIN core.roles r ON r.id=ur.role_id AND r.company_id=u.company_id
      WHERE u.company_id=$1 GROUP BY u.id ORDER BY u.display_name
    `, [COMPANY_ID]);
    res.json({ success: true, users: result.rows });
  } catch (error) {
    console.error('Load users failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not load users.' });
  }
});

adminRouter.get('/roles', authenticate, requireAdmin, async (_req, res) => {
  try {
    const result = await pool.query(`
      SELECT id,name,description FROM core.roles
      WHERE company_id=$1 AND name IN ('Administrator','Manager','Production','Inventory','Dispatch','Viewer')
      ORDER BY CASE name WHEN 'Administrator' THEN 1 WHEN 'Manager' THEN 2 WHEN 'Production' THEN 3 WHEN 'Inventory' THEN 4 WHEN 'Dispatch' THEN 5 ELSE 6 END
    `, [COMPANY_ID]);
    res.json({ success: true, roles: result.rows });
  } catch (error) {
    console.error('Load roles failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not load roles.' });
  }
});

adminRouter.post('/users', authenticate, requireAdmin, async (req, res) => {
  const username = clean(req.body?.username).toLowerCase();
  const displayName = clean(req.body?.displayName);
  const password = String(req.body?.password || '');
  const roleId = clean(req.body?.roleId);
  if (!/^[a-z0-9._-]{3,60}$/.test(username)) return res.status(400).json({ success: false, error: 'Username must be 3–60 characters using letters, numbers, dots, underscores, or hyphens.' });
  if (!displayName) return res.status(400).json({ success: false, error: 'Enter the user’s display name.' });
  if (password.length < 10) return res.status(400).json({ success: false, error: 'Use a password with at least 10 characters.' });
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const role = await client.query('SELECT id FROM core.roles WHERE id=$1 AND company_id=$2 AND name IN (\'Administrator\',\'Manager\',\'Production\',\'Inventory\',\'Dispatch\',\'Viewer\')', [roleId, COMPANY_ID]);
    if (!role.rows.length) throw Object.assign(new Error('Choose a valid role.'), { status: 400 });
    const user = await client.query(`INSERT INTO core.users(company_id,username,display_name,password_hash) VALUES($1,$2,$3,$4) RETURNING id,username,display_name,is_active`, [COMPANY_ID, username, displayName, passwordHash(password)]);
    await client.query('INSERT INTO core.user_roles(user_id,role_id) VALUES($1,$2)', [user.rows[0].id, roleId]);
    await client.query('COMMIT');
    res.status(201).json({ success: true, user: { ...user.rows[0], role_id: roleId } });
  } catch (error) {
    await client.query('ROLLBACK');
    if (error.code === '23505') return res.status(409).json({ success: false, error: 'That username is already in use.' });
    res.status(error.status || 500).json({ success: false, error: error.status ? error.message : 'Could not create user.' });
  } finally { client.release(); }
});

adminRouter.patch('/users/:id', authenticate, requireAdmin, async (req, res) => {
  const userId = clean(req.params.id);
  const displayName = req.body?.displayName == null ? null : clean(req.body.displayName);
  const password = req.body?.password == null ? '' : String(req.body.password);
  const roleId = req.body?.roleId == null ? null : clean(req.body.roleId);
  const isActive = req.body?.isActive;
  if (password && password.length < 10) return res.status(400).json({ success: false, error: 'Use a password with at least 10 characters.' });
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const existing = await client.query('SELECT id FROM core.users WHERE id=$1 AND company_id=$2 FOR UPDATE', [userId, COMPANY_ID]);
    if (!existing.rows.length) throw Object.assign(new Error('User not found.'), { status: 404 });
    const currentRoles = await client.query(`
      SELECT r.name FROM core.user_roles ur JOIN core.roles r ON r.id=ur.role_id WHERE ur.user_id=$1
    `, [userId]);
    const isCurrentAdmin = currentRoles.rows.some(row => row.name === 'Administrator');
    const demotingAdmin = isCurrentAdmin && roleId && (await client.query('SELECT name FROM core.roles WHERE id=$1', [roleId])).rows[0]?.name !== 'Administrator';
    const disablingAdmin = isCurrentAdmin && isActive === false;
    if (demotingAdmin || disablingAdmin) {
      const admins = await client.query(`
        SELECT COUNT(DISTINCT u.id)::int AS count FROM core.users u
        JOIN core.user_roles ur ON ur.user_id=u.id JOIN core.roles r ON r.id=ur.role_id
        WHERE u.company_id=$1 AND u.is_active=TRUE AND r.name='Administrator'
      `, [COMPANY_ID]);
      if (admins.rows[0].count <= 1) throw Object.assign(new Error('Keep at least one active administrator account.'), { status: 409 });
    }
    if (roleId) {
      const role = await client.query('SELECT id FROM core.roles WHERE id=$1 AND company_id=$2', [roleId, COMPANY_ID]);
      if (!role.rows.length) throw Object.assign(new Error('Choose a valid role.'), { status: 400 });
      await client.query('DELETE FROM core.user_roles WHERE user_id=$1', [userId]);
      await client.query('INSERT INTO core.user_roles(user_id,role_id) VALUES($1,$2)', [userId, roleId]);
    }
    await client.query(`UPDATE core.users SET
      display_name=COALESCE($1,display_name),
      password_hash=COALESCE($2,password_hash),
      is_active=COALESCE($3,is_active),updated_at=NOW()
      WHERE id=$4 AND company_id=$5`,
    [displayName, password ? passwordHash(password) : null, typeof isActive === 'boolean' ? isActive : null, userId, COMPANY_ID]);
    if (isActive === false || password) await client.query('DELETE FROM core.user_sessions WHERE user_id=$1', [userId]);
    await client.query('COMMIT');
    res.json({ success: true });
  } catch (error) {
    await client.query('ROLLBACK');
    res.status(error.status || 500).json({ success: false, error: error.status ? error.message : 'Could not update user.' });
  } finally { client.release(); }
});

module.exports = { router, adminRouter, passwordHash };

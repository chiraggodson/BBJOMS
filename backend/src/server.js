
require('dotenv').config();

const app = require('./app');
const { pool } = require('./db');
const { COMPANY_ID } = require('./config');
const crypto = require('node:crypto');

const PORT = Number(process.env.PORT) || 4000;
const HOST = '0.0.0.0';

function makePasswordHash(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(password, salt, 64, {
    N: 16384, r: 8, p: 1, maxmem: 64 * 1024 * 1024,
  });
  return `$scrypt$16384$8$1$${salt}$${hash.toString('hex')}`;
}

async function ensureBootstrapAdmin() {
  const username = String(process.env.BOOTSTRAP_ADMIN_USERNAME || '').trim().toLowerCase();
  const password = String(process.env.BOOTSTRAP_ADMIN_PASSWORD || '');
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`BBJOMS_BOOTSTRAP:${COMPANY_ID}`]);
    const admins = await client.query(`
      SELECT COUNT(DISTINCT u.id)::int AS count FROM core.users u
      JOIN core.user_roles ur ON ur.user_id=u.id JOIN core.roles r ON r.id=ur.role_id
      WHERE u.company_id=$1 AND u.is_active=TRUE AND r.name='Administrator'
    `, [COMPANY_ID]);
    if (admins.rows[0].count > 0) {
      await client.query('COMMIT');
      return;
    }
    if (!username || !password) {
      console.warn('No bootstrap administrator configured. Set BOOTSTRAP_ADMIN_USERNAME and BOOTSTRAP_ADMIN_PASSWORD before first sign-in.');
      await client.query('COMMIT');
      return;
    }
    if (password.length < 10 || /replace-with|change-me/i.test(password)) {
      throw new Error('Set BOOTSTRAP_ADMIN_PASSWORD to a unique password of at least 10 characters; the example placeholder cannot be used.');
    }
    const role = await client.query("SELECT id FROM core.roles WHERE company_id=$1 AND name='Administrator' LIMIT 1", [COMPANY_ID]);
    if (!role.rows.length) throw new Error('Administrator role not found. Apply migration 018 before starting the backend.');
    const user = await client.query(`
      INSERT INTO core.users(company_id,username,display_name,password_hash)
      VALUES($1,$2,'Administrator',$3) RETURNING id
    `, [COMPANY_ID, username, makePasswordHash(password)]);
    await client.query('INSERT INTO core.user_roles(user_id,role_id) VALUES($1,$2)', [user.rows[0].id, role.rows[0].id]);
    await client.query('COMMIT');
    console.log(`Created the initial administrator account: ${username}`);
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
}

async function startServer() {
  try {
    // Verify DB connection
    await pool.query('SELECT NOW()');
    await ensureBootstrapAdmin();

    console.log('=================================');
    console.log('🚀 Starting BBJOMS');
    console.log(`🌍 Environment: ${process.env.NODE_ENV || 'development'}`);
    console.log('=================================');

    const server = app.listen(PORT, HOST, () => {
      console.log(`✅ Server running on port ${PORT}`);
      console.log(`🌐 Local: http://localhost:${PORT}`);
      console.log('=================================');
    });

    // Graceful shutdown
    const shutdown = async () => {
      console.log('\n🛑 Gracefully shutting down...');

      await pool.end();

      server.close(() => {
        console.log('✅ Server closed');
        process.exit(0);
      });
    };

    process.on('SIGINT', shutdown);
    process.on('SIGTERM', shutdown);

  } catch (error) {
    console.error('❌ Failed to start server');
    console.error(error.message);
    process.exit(1);
  }
}

startServer();
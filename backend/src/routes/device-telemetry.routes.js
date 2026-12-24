const express = require('express');
const crypto = require('node:crypto');
const router = express.Router();
const { pool } = require('../db');
const { COMPANY_ID } = require('../config');

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function getDeviceKeyMap() {
  const raw = process.env.MACHINE_DEVICE_KEYS_JSON || '{}';
  try {
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

function safeEqual(a, b) {
  const left = Buffer.from(String(a));
  const right = Buffer.from(String(b));
  return left.length === right.length && crypto.timingSafeEqual(left, right);
}

function authenticateMachineDevice(req, res, next) {
  const machineId = String(req.params.machineId || '').trim();
  if (!UUID_RE.test(machineId)) {
    return res.status(400).json({ success: false, error: 'A valid machine UUID is required.' });
  }

  const authorization = String(req.headers.authorization || '');
  const match = authorization.match(/^Bearer\s+(.+)$/i);
  const configuredKey = getDeviceKeyMap()[machineId];
  if (!match || typeof configuredKey !== 'string' || !configuredKey || !safeEqual(match[1], configuredKey)) {
    return res.status(401).json({ success: false, error: 'Invalid machine device credentials.' });
  }
  next();
}

router.post('/machines/:machineId', authenticateMachineDevice, async (req, res) => {
  const machineId = req.params.machineId;
  const rpm = Number(req.body?.rpm);
  const pulseCount = Number(req.body?.pulse_count);
  const totalPulses = String(req.body?.total_pulses ?? '');
  const ppr = Number(req.body?.pulses_per_revolution);
  const totalRevolutions = Number(req.body?.total_revolutions);
  const uptimeSeconds = Number(req.body?.uptime_seconds);
  const signalAgeMs = Number(req.body?.signal_age_ms);
  const status = String(req.body?.status || '').trim().toUpperCase();
  const firmwareVersion = String(req.body?.firmware_version || '').trim().slice(0, 32);

  if (!Number.isFinite(rpm) || rpm < 0 || rpm > 2000 ||
      !Number.isInteger(pulseCount) || pulseCount < 0 ||
      !/^\d{1,19}$/.test(totalPulses) ||
      !Number.isFinite(ppr) || ppr <= 0 || ppr > 1000 ||
      !Number.isFinite(totalRevolutions) || totalRevolutions < 0 ||
      !Number.isInteger(uptimeSeconds) || uptimeSeconds < 0 ||
      !Number.isInteger(signalAgeMs) || signalAgeMs < 0 ||
      !['RUNNING', 'IDLE'].includes(status)) {
    return res.status(400).json({ success: false, error: 'Telemetry payload is invalid.' });
  }

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const machine = await client.query(`
      SELECT id, status
      FROM master.machines
      WHERE id=$1 AND company_id=$2 AND is_active=TRUE
      FOR UPDATE
    `, [machineId, COMPANY_ID]);

    if (!machine.rows.length) {
      await client.query('ROLLBACK');
      return res.status(404).json({ success: false, error: 'Active machine not found.' });
    }

    await client.query(`
      INSERT INTO monitoring.machine_telemetry (
        company_id, machine_id, rpm, status, pulse_count, total_pulses,
        pulses_per_revolution, total_revolutions, uptime_seconds,
        signal_age_ms, firmware_version, received_at
      ) VALUES ($1,$2,$3,$4,$5,$6::bigint,$7,$8,$9,$10,$11,NOW())
    `, [COMPANY_ID, machineId, rpm, status, pulseCount, totalPulses, ppr,
        totalRevolutions, uptimeSeconds, signalAgeMs, firmwareVersion]);

    // Do not overwrite master.machines.counter: BBJOMS uses that field for its
    // existing production/roll calculation, not as the lifetime pulse counter.
    // Preserve operator-selected PAUSED and MAINTENANCE states.
    await client.query(`
      UPDATE master.machines
      SET rpm=$1,
          status=CASE WHEN status IN ('PAUSED','MAINTENANCE') THEN status ELSE $2 END,
          updated_at=NOW()
      WHERE id=$3 AND company_id=$4
    `, [rpm, status, machineId, COMPANY_ID]);

    await client.query('COMMIT');
    return res.status(202).json({
      success: true,
      accepted: true,
      machine_id: machineId,
      received_at: new Date().toISOString(),
    });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('Machine telemetry receive failed:', error);
    return res.status(500).json({ success: false, error: 'Failed to save machine telemetry.' });
  } finally {
    client.release();
  }
});

module.exports = router;

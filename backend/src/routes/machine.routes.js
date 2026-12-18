const express = require('express');
const router = express.Router();
const { pool } = require('../db');

const { COMPANY_ID } = require('../config');

const MACHINE_TYPES = new Set(['INTERLOCK', 'SINKER', 'INTERLOCK_JACQ', 'SINKER_JACQ', 'OTHER']);

const MACHINE_STATUSES = new Set([
  'IDLE',
  'RUNNING',
  'PAUSED',
  'MAINTENANCE',
  'OFFLINE',
]);
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function optionalNumber(value) {
  if (value == null || value === '') return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : Number.NaN;
}

function mapMachine(row) {
  const rpm = Number(row.rpm) || 0;
  const counter = Number(row.counter) || 0;
  const rollSize = Number(row.roll_size) || 0;
  const kgPerHour = counter > 0 ? (24 * (rpm * 60)) / counter : 0;
  const kg24h = kgPerHour * 24;
  return {
    id: row.id,
    machine_no: row.machine_no,
    machine_name: row.machine_name || '',
    machine_type: row.machine_type || 'OTHER',
    design_id: row.design_id == null ? null : String(row.design_id),
    design_no: row.design_no || '',
    gauge: row.gauge == null ? null : Number(row.gauge),
    feeder_count: Number(row.feeder_count) || 0,
    dial: row.dial == null ? null : Number(row.dial),
    cylinder: row.cylinder == null ? null : Number(row.cylinder),
    dial_needle_count: Number(row.dial_needle_count) || 0,
    cylinder_needle_count: Number(row.cylinder_needle_count) || 0,
    dial_needle_id: row.dial_needle_id == null ? null : String(row.dial_needle_id),
    dial_needle_name: row.dial_needle_name || '',
    cylinder_needle_id: row.cylinder_needle_id == null ? null : String(row.cylinder_needle_id),
    cylinder_needle_name: row.cylinder_needle_name || '',
    ir_count: Number(row.ir_count) || 0,
    sft_count: Number(row.sft_count) || 0,
    mer_count: Number(row.mer_count) || 0,
    adjustment_count: Number(row.adjustment_count) || 0,
    current_productions: row.current_productions || [],
    machine_type_label: row.machine_type || row.machine_group_name || '',
    floor: row.floor || row.floor_name || '',
    status: row.status,
    rpm, counter, roll_size: rollSize,
    kg_per_hour: Number(kgPerHour.toFixed(2)),
    kg_24h: Number(kg24h.toFixed(2)),
    estimated_rolls_24h: rollSize > 0 ? Math.floor(kg24h / rollSize) : 0,
    is_active: row.is_active,
    created_at: row.created_at,
    updated_at: row.updated_at,
  };
}

const selectSql = `
  SELECT
    m.id, m.machine_no, m.machine_name, m.machine_type, m.design_id, d.design_no, m.gauge, m.dial,
    m.feeder_count, m.cylinder, m.dial_needle_count, m.cylinder_needle_count,
    m.dial_needle_id, dn.name AS dial_needle_name,
    m.cylinder_needle_id, cn.name AS cylinder_needle_name,
    m.ir_count, m.sft_count, m.mer_count, m.adjustment_count,
    m.status, m.rpm, m.counter, m.roll_size, m.is_active,
    m.created_at, m.updated_at,
    COALESCE(mg.name, '') AS machine_group_name,
    COALESCE(f.name, '') AS floor_name,
    COALESCE(cp.current_productions, '[]'::json) AS current_productions
  FROM master.machines m
  LEFT JOIN master.machine_groups mg ON mg.id = m.machine_group_id
  LEFT JOIN master.floors f ON f.id = m.floor_id
  LEFT JOIN master.designs d ON d.id = m.design_id AND d.company_id = m.company_id
  LEFT JOIN inventory.needles dn ON dn.id = m.dial_needle_id AND dn.company_id=m.company_id
  LEFT JOIN inventory.needles cn ON cn.id = m.cylinder_needle_id AND cn.company_id=m.company_id
  LEFT JOIN LATERAL (
    SELECT json_agg(json_build_object(
      'job_no', active.job_no,
      'party_name', active.party_name,
      'fabric_name', active.fabric_name,
      'diameter', active.diameter,
      'gsm', active.gsm,
      'stitch_length', active.stitch_length,
      'produced_kg', active.produced_kg,
      'order_quantity_kg', active.order_quantity_kg
    ) ORDER BY active.job_date DESC, active.created_at DESC) AS current_productions
    FROM (
      SELECT j.id, j.job_no, j.job_date, j.created_at, j.diameter, j.gsm,
        j.stitch_length, j.order_quantity_kg,
        COALESCE(p.name, '') AS party_name,
        COALESCE(fab.name, '') AS fabric_name,
        COALESCE(prod.produced_kg, 0)::float AS produced_kg
      FROM jobwork.job_order_machines jom
      JOIN jobwork.job_orders j ON j.id = jom.job_order_id
      LEFT JOIN master.parties p ON p.id = j.party_id
      LEFT JOIN master.fabrics fab ON fab.id = j.fabric_id
      LEFT JOIN LATERAL (
        SELECT COALESCE(SUM(r.net_weight_kg), 0) AS produced_kg
        FROM production.fabric_production fp
        JOIN production.fabric_production_rolls r ON r.production_id = fp.id
        WHERE fp.company_id = m.company_id
          AND fp.job_order_id = j.id
          AND fp.machine_id = m.id
          AND fp.status = 'POSTED'
      ) prod ON true
      WHERE jom.machine_id = m.id
        AND j.company_id = m.company_id
        AND j.status IN ('OPEN', 'RUNNING', 'PAUSED', 'YARN_REQUIRED')
      ORDER BY j.job_date DESC, j.created_at DESC
      LIMIT 5
    ) active
  ) cp ON true
`;

router.get('/', async (req, res) => {
  try {
    const result = await pool.query(`
      ${selectSql}
      WHERE m.company_id = $1 AND m.is_active = TRUE
      ORDER BY CASE WHEN TRIM(m.machine_no) ~ '^\\d+$' THEN CAST(TRIM(m.machine_no) AS INTEGER) ELSE NULL END ASC NULLS LAST, m.machine_no ASC
    `, [COMPANY_ID]);
    return res.status(200).json(result.rows.map(mapMachine));
  } catch (error) {
    console.error('Get machines failed:', error);
    return res.status(500).json({ success: false, error: 'Failed to load machines', details: error.message });
  }
});

router.get('/production-comparison', async (req, res) => {
  const date = String(req.query.date || '').trim();
  const parsedDate = new Date(`${date}T00:00:00.000Z`);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(parsedDate.getTime()) || parsedDate.toISOString().slice(0, 10) !== date) {
    return res.status(400).json({ success: false, error: 'Choose a valid production date.' });
  }
  try {
    const result = await pool.query(`
      SELECT m.id,m.machine_no,m.machine_name,m.rpm,m.counter,
        COALESCE(actual.actual_kg,0)::float AS actual_kg
      FROM master.machines m
      LEFT JOIN (
        SELECT fp.machine_id,SUM(r.net_weight_kg)::float AS actual_kg
        FROM production.fabric_production fp
        JOIN production.fabric_production_rolls r ON r.production_id=fp.id
        WHERE fp.company_id=$1 AND fp.financial_year_id=$2
          AND fp.production_date=$3::date AND fp.status='POSTED'
        GROUP BY fp.machine_id
      ) actual ON actual.machine_id=m.id
      WHERE m.company_id=$1 AND m.is_active=TRUE
      ORDER BY CASE WHEN TRIM(m.machine_no) ~ '^\\d+$' THEN CAST(TRIM(m.machine_no) AS INTEGER) ELSE NULL END ASC NULLS LAST,m.machine_no ASC
    `, [COMPANY_ID, req.financialYearId, date]);
    const machines = result.rows.map(row => {
      const rpm = Number(row.rpm) || 0;
      const counter = Number(row.counter) || 0;
      const estimatedKgPerHour = counter > 0 ? (24 * rpm * 60) / counter : 0;
      const estimatedKg24h = estimatedKgPerHour * 24;
      const actualKg = Number(row.actual_kg) || 0;
      return {
        machine_id: row.id,
        machine_no: row.machine_no,
        machine_name: row.machine_name || '',
        estimated_kg_per_hour: Number(estimatedKgPerHour.toFixed(2)),
        estimated_kg_24h: Number(estimatedKg24h.toFixed(2)),
        actual_kg: Number(actualKg.toFixed(2)),
        variance_kg: Number((actualKg - estimatedKg24h).toFixed(2)),
        performance_percent: estimatedKg24h > 0 ? Number(((actualKg / estimatedKg24h) * 100).toFixed(1)) : null,
      };
    });
    return res.json({ success: true, date, machines });
  } catch (error) {
    console.error('Get machine production comparison failed:', error);
    return res.status(500).json({ success: false, error: 'Failed to load machine production comparison.' });
  }
});
router.get('/:id', async (req, res) => {
  try {
    const result = await pool.query(`
      ${selectSql}
      WHERE m.id = $1 AND m.company_id = $2
      LIMIT 1
    `, [req.params.id, COMPANY_ID]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Machine not found' });
    return res.json(mapMachine(result.rows[0]));
  } catch (error) {
    console.error('Get machine failed:', error);
    return res.status(500).json({ success: false, error: 'Failed to load machine', details: error.message });
  }
});

router.post('/', async (req, res) => {
  try {
    const machineNo = String(req.body?.machine_no ?? '').trim();
    if (!machineNo) return res.status(400).json({ success: false, error: 'Machine number is required' });
    const status = String(req.body?.status || 'IDLE').trim().toUpperCase();
    if (!MACHINE_STATUSES.has(status)) return res.status(400).json({ success: false, error: 'Invalid machine status' });
    const machineType = String(req.body?.machine_type || 'OTHER').trim().toUpperCase();
    if (!MACHINE_TYPES.has(machineType)) return res.status(400).json({ success: false, error: 'Choose Interlock, Sinker, Interlock Jacq., Sinker Jacq. or Unclassified' });
    const designId = String(req.body?.design_id || '').trim() || null;
    if (designId && !UUID_RE.test(designId)) return res.status(400).json({ success: false, error: 'Choose a valid design from the design library' });
    if (machineType.endsWith('_JACQ') && status === 'RUNNING' && !designId) {
      return res.status(400).json({ success: false, error: 'Assign a design number before setting a Jacquard machine to Running' });
    }
    if (designId) {
      const requiredType = machineType.endsWith('_JACQ') ? machineType : null;
      const design = await pool.query(`
        SELECT id FROM master.designs
        WHERE id=$1 AND company_id=$2 AND ($3::text IS NULL OR machine_type=$3)
      `, [designId, COMPANY_ID, requiredType]);
      if (!design.rows.length) return res.status(400).json({ success: false, error: 'Choose a valid design from the design library' });
    }

    const rpm = Number(req.body?.rpm) || 0;
    const counter = Number(req.body?.counter) || 0;
    const rollSize = Number(req.body?.roll_size) || 0;
    const isSinker = machineType === 'SINKER' || machineType === 'SINKER_JACQ';
    const storedGauge = isSinker ? null : optionalNumber(req.body?.gauge);
    const dial = isSinker ? null : optionalNumber(req.body?.dial);
    const cylinder = optionalNumber(req.body?.cylinder);
    const feederCount = Number(req.body?.feeder_count ?? 0);
    const dialNeedleCount = Number(req.body?.dial_needle_count ?? 0);
    const cylinderNeedleCount = Number(req.body?.cylinder_needle_count ?? 0);
    const dialNeedleId = String(req.body?.dial_needle_id || '').trim() || null;
    const cylinderNeedleId = String(req.body?.cylinder_needle_id || '').trim() || null;
    const counts = ['ir_count', 'sft_count', 'mer_count', 'adjustment_count'].map(key => {
      const value = Number(req.body?.[key] ?? 0);
      return Number.isInteger(value) ? value : Number.NaN;
    });
    if ([rpm, counter, rollSize, storedGauge, dial, cylinder, feederCount, dialNeedleCount, cylinderNeedleCount, ...counts].some(value => value !== null && (!Number.isFinite(value) || value < 0)) || ![feederCount,dialNeedleCount,cylinderNeedleCount,...counts].every(Number.isInteger)) {
      return res.status(400).json({ success: false, error: 'Machine specifications and counts must be non-negative numbers; counts must be whole numbers' });
    }
    for (const needleId of [dialNeedleId,cylinderNeedleId].filter(Boolean)) {
      if (!UUID_RE.test(needleId)) return res.status(400).json({ success: false, error: 'Choose a valid needle from inventory' });
      const needle = await pool.query('SELECT id FROM inventory.needles WHERE id=$1 AND company_id=$2 AND is_active=TRUE', [needleId,COMPANY_ID]);
      if (!needle.rows.length) return res.status(400).json({ success: false, error: 'Choose a valid needle from inventory' });
    }

    const duplicate = await pool.query(`
      SELECT id FROM master.machines
      WHERE company_id = $1 AND machine_no = $2 LIMIT 1
    `, [COMPANY_ID, machineNo]);
    if (duplicate.rows.length) return res.status(409).json({ success: false, error: `Machine "${machineNo}" already exists` });

    let groupId = null;
    let floorId = null;
    if (req.body?.machine_group_id) {
      const r = await pool.query(`SELECT id FROM master.machine_groups WHERE id=$1 AND company_id=$2`, [req.body.machine_group_id, COMPANY_ID]);
      if (!r.rows.length) return res.status(400).json({ success: false, error: 'Invalid machine group' });
      groupId = req.body.machine_group_id;
    }
    if (req.body?.floor_id) {
      const r = await pool.query(`SELECT id FROM master.floors WHERE id=$1 AND company_id=$2`, [req.body.floor_id, COMPANY_ID]);
      if (!r.rows.length) return res.status(400).json({ success: false, error: 'Invalid floor' });
      floorId = req.body.floor_id;
    }

    const result = await pool.query(`
      INSERT INTO master.machines (
        company_id, machine_no, machine_name, machine_type, gauge, dial, cylinder,
        feeder_count, dial_needle_count, cylinder_needle_count, dial_needle_id, cylinder_needle_id,
        ir_count, sft_count, mer_count, adjustment_count,
        machine_group_id, floor_id, status, rpm, counter, roll_size, is_active, design_id
      )
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22,$23,$24)
      RETURNING id
    `, [
      COMPANY_ID, machineNo, String(req.body?.machine_name ?? '').trim(), machineType,
      storedGauge, dial, cylinder, feederCount, dialNeedleCount, cylinderNeedleCount, dialNeedleId, cylinderNeedleId, ...counts, groupId, floorId, status,
      rpm, counter, rollSize, req.body?.is_active !== false, designId
    ]);
    const full = await pool.query(`${selectSql} WHERE m.id=$1`, [result.rows[0].id]);
    return res.status(201).json({ success: true, message: 'Machine added successfully', machine: mapMachine(full.rows[0]) });
  } catch (error) {
    console.error('Add machine failed:', error);
    return res.status(error.code === '23505' ? 409 : 500).json({
      success: false,
      error: error.code === '23505' ? 'A machine with this machine number already exists' : 'Failed to add machine',
      details: error.message
    });
  }
});
router.patch('/:id/status', async (req, res) => {
  try {
    const status = String(req.body?.status ?? '').trim().toUpperCase();
    if (!MACHINE_STATUSES.has(status)) {
      return res.status(400).json({
        success: false,
        error: 'Status must be IDLE, RUNNING, PAUSED, MAINTENANCE or OFFLINE',
      });
    }

    if (status === 'RUNNING') {
      const assigned = await pool.query(`
        SELECT m.machine_type, m.design_id, d.machine_type AS design_machine_type
        FROM master.machines m
        LEFT JOIN master.designs d ON d.id=m.design_id AND d.company_id=m.company_id
        WHERE m.id=$1 AND m.company_id=$2 AND m.is_active=TRUE
      `, [req.params.id, COMPANY_ID]);
      if (assigned.rows.length && String(assigned.rows[0].machine_type).endsWith('_JACQ') &&
          (!assigned.rows[0].design_id || assigned.rows[0].design_machine_type !== assigned.rows[0].machine_type)) {
        return res.status(409).json({ success: false, error: 'Assign a design number before setting this Jacquard machine to Running' });
      }
    }

    const result = await pool.query(`
      UPDATE master.machines
      SET status=$1, updated_at=NOW()
      WHERE id=$2 AND company_id=$3 AND is_active=TRUE
      RETURNING id
    `, [status, req.params.id, COMPANY_ID]);

    if (!result.rows.length) {
      return res.status(404).json({ success: false, error: 'Machine not found' });
    }

    const full = await pool.query(`${selectSql} WHERE m.id=$1 AND m.company_id=$2`, [req.params.id, COMPANY_ID]);
    return res.json({
      success: true,
      message: 'Machine status updated successfully',
      machine: mapMachine(full.rows[0]),
    });
  } catch (error) {
    console.error('Update machine status failed:', error);
    return res.status(500).json({
      success: false,
      error: 'Failed to update machine status',
      details: error.message,
    });
  }
});
router.put('/:id', async (req, res) => {
  try {
    const machineNo = String(req.body?.machine_no ?? '').trim();
    if (!machineNo) return res.status(400).json({ success: false, error: 'Machine number is required' });
    const status = String(req.body?.status || 'IDLE').trim().toUpperCase();
    if (!MACHINE_STATUSES.has(status)) return res.status(400).json({ success: false, error: 'Invalid machine status' });
    const has = key => Object.prototype.hasOwnProperty.call(req.body || {}, key);
    const machineType = has('machine_type') ? String(req.body.machine_type || 'OTHER').trim().toUpperCase() : null;
    if (machineType && !MACHINE_TYPES.has(machineType)) return res.status(400).json({ success: false, error: 'Choose Interlock, Sinker, Interlock Jacq., Sinker Jacq. or Unclassified' });
    const current = await pool.query('SELECT machine_type, design_id FROM master.machines WHERE id=$1 AND company_id=$2', [req.params.id, COMPANY_ID]);
    if (!current.rows.length) return res.status(404).json({ success: false, error: 'Machine not found' });
    const designId = has('design_id') ? (String(req.body.design_id || '').trim() || null) : current.rows[0].design_id;
    if (designId && !UUID_RE.test(String(designId))) return res.status(400).json({ success: false, error: 'Choose a valid design from the design library' });
    const effectiveType = machineType || current.rows[0].machine_type;
    if (effectiveType.endsWith('_JACQ') && status === 'RUNNING' && !designId) {
      return res.status(409).json({ success: false, error: 'Assign a design number before setting a Jacquard machine to Running' });
    }
    if (designId) {
      const requiredType = effectiveType.endsWith('_JACQ') ? effectiveType : null;
      const design = await pool.query(`
        SELECT id FROM master.designs
        WHERE id=$1 AND company_id=$2 AND ($3::text IS NULL OR machine_type=$3)
      `, [designId, COMPANY_ID, requiredType]);
      if (!design.rows.length) return res.status(400).json({ success: false, error: 'Choose a valid design from the design library' });
    }

    const rpm = Number(req.body?.rpm) || 0;
    const counter = Number(req.body?.counter) || 0;
    const rollSize = Number(req.body?.roll_size) || 0;
    const optional = key => has(key) ? optionalNumber(req.body[key]) : null;
    const gauge = optional('gauge');
    const dial = optional('dial');
    const cylinder = optional('cylinder');
    const feederCount = has('feeder_count') ? Number(req.body.feeder_count ?? 0) : null;
    const dialNeedleCount = has('dial_needle_count') ? Number(req.body.dial_needle_count ?? 0) : null;
    const cylinderNeedleCount = has('cylinder_needle_count') ? Number(req.body.cylinder_needle_count ?? 0) : null;
    const dialNeedleId = has('dial_needle_id') ? (String(req.body.dial_needle_id || '').trim() || null) : undefined;
    const cylinderNeedleId = has('cylinder_needle_id') ? (String(req.body.cylinder_needle_id || '').trim() || null) : undefined;
    const count = key => has(key) ? Number(req.body[key] ?? 0) : null;
    const counts = ['ir_count','sft_count','mer_count','adjustment_count'].map(count);
    const newCounts = [feederCount,dialNeedleCount,cylinderNeedleCount];
    const needleIds = [dialNeedleId,cylinderNeedleId].filter(id => id !== undefined && id !== null);
    const numeric = [rpm,counter,rollSize,...counts.filter(value => value !== null),...newCounts.filter(value => value !== null),...([gauge,dial,cylinder].filter((value, i) => [has('gauge'),has('dial'),has('cylinder')][i] && value !== null))];
    if (numeric.some(value => !Number.isFinite(value) || value < 0) || [...counts,...newCounts].some(value => value !== null && !Number.isInteger(value))) {
      return res.status(400).json({ success: false, error: 'Machine specifications and counts must be non-negative numbers; counts must be whole numbers' });
    }
    for (const needleId of needleIds) {
      if (!UUID_RE.test(needleId)) return res.status(400).json({ success: false, error: 'Choose a valid needle from inventory' });
      const needle = await pool.query('SELECT id FROM inventory.needles WHERE id=$1 AND company_id=$2 AND is_active=TRUE', [needleId,COMPANY_ID]);
      if (!needle.rows.length) return res.status(400).json({ success: false, error: 'Choose a valid needle from inventory' });
    }

    const result = await pool.query(`
      UPDATE master.machines
      SET machine_no=$1, status=$2, rpm=$3, counter=$4, roll_size=$5,
        machine_name=CASE WHEN $6 THEN $7 ELSE machine_name END,
        machine_type=COALESCE($8,machine_type),
        gauge=CASE WHEN $8 IN ('SINKER','SINKER_JACQ') THEN NULL WHEN $9 THEN $10::numeric ELSE gauge END,
        dial=CASE WHEN $8 IN ('SINKER','SINKER_JACQ') THEN NULL WHEN $11 THEN $12::numeric ELSE dial END,
        cylinder=CASE WHEN $13 THEN $14::numeric ELSE cylinder END,
        feeder_count=CASE WHEN $15 THEN $16 ELSE feeder_count END,
        dial_needle_count=CASE WHEN $17 THEN $18 ELSE dial_needle_count END,
        cylinder_needle_count=CASE WHEN $19 THEN $20 ELSE cylinder_needle_count END,
        dial_needle_id=CASE WHEN $21 THEN $22::uuid ELSE dial_needle_id END,
        cylinder_needle_id=CASE WHEN $23 THEN $24::uuid ELSE cylinder_needle_id END,
        ir_count=CASE WHEN $25 THEN $26 ELSE ir_count END,
        sft_count=CASE WHEN $27 THEN $28 ELSE sft_count END,
        mer_count=CASE WHEN $29 THEN $30 ELSE mer_count END,
        adjustment_count=CASE WHEN $31 THEN $32 ELSE adjustment_count END,
        design_id=CASE WHEN $33 THEN $34::uuid ELSE design_id END,
        updated_at=NOW()
      WHERE id=$35 AND company_id=$36
      RETURNING id
    `, [
      machineNo,status,rpm,counter,rollSize,has('machine_name'),String(req.body?.machine_name ?? '').trim(),machineType,
      has('gauge'),gauge,has('dial'),dial,has('cylinder'),cylinder,
      has('feeder_count'),feederCount,has('dial_needle_count'),dialNeedleCount,has('cylinder_needle_count'),cylinderNeedleCount,
      has('dial_needle_id'),dialNeedleId,has('cylinder_needle_id'),cylinderNeedleId,
      has('ir_count'),counts[0],has('sft_count'),counts[1],has('mer_count'),counts[2],has('adjustment_count'),counts[3],
      has('design_id'),designId,req.params.id,COMPANY_ID
    ]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Machine not found' });
    const full = await pool.query(`${selectSql} WHERE m.id=$1`, [req.params.id]);
    return res.json({ success: true, message: 'Machine updated successfully', machine: mapMachine(full.rows[0]) });
  } catch (error) {
    console.error('Update machine failed:', error);
    return res.status(error.code === '23505' ? 409 : 500).json({
      success: false,
      error: error.code === '23505' ? 'A machine with this machine number already exists' : 'Failed to update machine',
      details: error.message
    });
  }
});
module.exports = router;


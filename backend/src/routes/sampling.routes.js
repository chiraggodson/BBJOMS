const express = require('express');
const { pool } = require('../db');
const { COMPANY_ID } = require('../config');
const router = express.Router();

const clean = value => value == null ? '' : String(value).trim();
const number = value => { const n = Number(value); return Number.isFinite(n) ? n : 0; };
const statuses = new Set(['OPEN', 'IN_PROGRESS', 'READY', 'CLOSED', 'CANCELLED']);

const selectOrders = `
  SELECT s.id, s.sampling_no, s.sample_date, s.party_id, p.name AS party_name,
    s.fabric_id, f.name AS fabric_name, s.gsm, s.sample_quantity_kg,
    s.finished_quantity_kg, s.machine_id, COALESCE(m.machine_no,'') AS machine_no,
    s.status, s.notes, s.created_at,
    COALESCE(y.yarns, '[]'::json) AS yarns,
    COALESCE(y.total_yarn_charge, 0)::float AS total_yarn_charge
  FROM jobwork.sampling_orders s
  JOIN master.parties p ON p.id=s.party_id
  JOIN master.fabrics f ON f.id=s.fabric_id
  LEFT JOIN master.machines m ON m.id=s.machine_id
  LEFT JOIN LATERAL (
    SELECT json_agg(json_build_object(
      'yarn_id', sy.yarn_id, 'yarn_name', ym.name, 'yarn_count', ym.count,
      'source_type', sy.source_type, 'source_party_id', sy.source_party_id,
      'source_party_name', COALESCE(sp.name,''), 'required_kg', sy.required_kg,
      'charge_amount', sy.manual_charge_amount
    ) ORDER BY ym.name) AS yarns,
    SUM(sy.manual_charge_amount) AS total_yarn_charge
    FROM jobwork.sampling_order_yarns sy
    JOIN master.yarns ym ON ym.id=sy.yarn_id
    LEFT JOIN master.parties sp ON sp.id=sy.source_party_id
    WHERE sy.sampling_order_id=s.id
  ) y ON true
  WHERE s.company_id=$1`;

router.get('/', async (req, res) => {
  try {
    const values = [COMPANY_ID];
    let where = '';
    const search = clean(req.query.search);
    if (search) {
      values.push(`%${search}%`);
      where = ` AND (s.sampling_no ILIKE $2 OR p.name ILIKE $2 OR f.name ILIKE $2)`;
    }
    const result = await pool.query(`${selectOrders}${where} ORDER BY s.sample_date DESC, s.created_at DESC`, values);
    res.json({ success: true, samplings: result.rows });
  } catch (error) {
    console.error('Get samplings failed:', error);
    res.status(500).json({ success: false, error: 'Could not load sampling orders.' });
  }
});

router.get('/:id', async (req, res) => {
  try {
    const result = await pool.query(`${selectOrders} AND s.id=$2 LIMIT 1`, [COMPANY_ID, req.params.id]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Sampling order not found.' });
    res.json({ success: true, sampling: result.rows[0] });
  } catch (error) {
    console.error('Get sampling failed:', error);
    res.status(500).json({ success: false, error: 'Could not load sampling order.' });
  }
});

router.post('/', async (req, res) => {
  const b = req.body || {};
  const partyId = clean(b.party_id);
  const fabricId = clean(b.fabric_id);
  const machineId = clean(b.machine_id) || null;
  const gsm = number(b.gsm);
  const quantity = number(b.sample_quantity_kg);
  const yarns = Array.isArray(b.yarns) ? b.yarns : [];
  if (!partyId || !fabricId || gsm <= 0 || quantity <= 0 || !yarns.length) {
    return res.status(400).json({ success: false, error: 'Customer, fabric, GSM, sample quantity and at least one yarn are required.' });
  }
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const fy = await client.query(`SELECT id FROM core.financial_years WHERE company_id=$1 AND is_current AND NOT is_closed LIMIT 1`, [COMPANY_ID]);
    if (!fy.rows.length) throw new Error('No open financial year exists.');
    const party = await client.query(`SELECT id FROM master.parties WHERE id=$1 AND company_id=$2 AND is_active`, [partyId, COMPANY_ID]);
    if (!party.rows.length) throw new Error('Select an active customer.');
    const fabric = await client.query(`SELECT id FROM master.fabrics WHERE id=$1 AND company_id=$2 AND is_active`, [fabricId, COMPANY_ID]);
    if (!fabric.rows.length) throw new Error('Select an active fabric.');
    if (machineId) {
      const machine = await client.query(`SELECT id FROM master.machines WHERE id=$1 AND company_id=$2 AND is_active`, [machineId, COMPANY_ID]);
      if (!machine.rows.length) throw new Error('Selected machine is not active.');
    }
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`SAMPLING:${COMPANY_ID}`]);
    const next = await client.query(`SELECT nextval('jobwork.sampling_no_seq') AS n`);
    const samplingNo = `SAMP-${String(next.rows[0].n).padStart(6, '0')}`;
    const inserted = await client.query(`
      INSERT INTO jobwork.sampling_orders(company_id, financial_year_id, sampling_no, sample_date,
        party_id, fabric_id, gsm, sample_quantity_kg, machine_id, notes)
      VALUES($1,$2,$3,COALESCE($4::date,CURRENT_DATE),$5,$6,$7,$8,$9,$10)
      RETURNING id
    `, [COMPANY_ID, fy.rows[0].id, samplingNo, b.sample_date || null, partyId, fabricId, gsm, quantity, machineId, clean(b.notes) || null]);
    for (const item of yarns) {
      const yarnId = clean(item.yarn_id);
      const kg = number(item.required_kg);
      const sourceType = clean(item.source_type).toUpperCase();
      const sourcePartyId = clean(item.source_party_id) || null;
      const charge = number(item.charge_amount);
      if (!yarnId || kg <= 0 || !['CUSTOMER','OTHER_CUSTOMER'].includes(sourceType)) throw new Error('Every yarn line needs a yarn, positive quantity and source.');
      if (sourceType === 'CUSTOMER' && (sourcePartyId || charge !== 0)) throw new Error('Customer supplied yarn cannot have a supplier or yarn charge.');
      if (sourceType === 'OTHER_CUSTOMER' && (!sourcePartyId || sourcePartyId === partyId || charge <= 0)) throw new Error('Borrowed yarn needs a different supplying customer and a positive manually entered charge.');
      const yarn = await client.query(`SELECT id FROM master.yarns WHERE id=$1 AND company_id=$2 AND is_active`, [yarnId, COMPANY_ID]);
      if (!yarn.rows.length) throw new Error('A selected yarn is inactive or no longer available.');
      if (sourcePartyId) {
        const supplier = await client.query(`SELECT id FROM master.parties WHERE id=$1 AND company_id=$2 AND is_active`, [sourcePartyId, COMPANY_ID]);
        if (!supplier.rows.length) throw new Error('A yarn supplying customer is inactive or no longer available.');
      }
      await client.query(`INSERT INTO jobwork.sampling_order_yarns(sampling_order_id,yarn_id,source_type,source_party_id,required_kg,charge_per_kg,manual_charge_amount) VALUES($1,$2,$3,$4,$5,0,$6)`, [inserted.rows[0].id, yarnId, sourceType, sourcePartyId, kg, sourceType === 'OTHER_CUSTOMER' ? charge : 0]);
    }
    const saved = await client.query(`${selectOrders} AND s.id=$2 LIMIT 1`, [COMPANY_ID, inserted.rows[0].id]);
    await client.query('COMMIT');
    res.status(201).json({ success: true, sampling: saved.rows[0] });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('Create sampling failed:', error);
    res.status(400).json({ success: false, error: error.message || 'Could not create sampling order.' });
  } finally { client.release(); }
});

router.patch('/:id/production', async (req, res) => {
  const status = clean(req.body?.status).toUpperCase();
  const finished = Number(req.body?.finished_quantity_kg);
  if (!statuses.has(status) || !Number.isFinite(finished) || finished < 0) {
    return res.status(400).json({ success: false, error: 'Choose a valid status and enter a non-negative finished quantity.' });
  }
  try {
    const result = await pool.query(`
      UPDATE jobwork.sampling_orders
      SET status=$1, finished_quantity_kg=$2, updated_at=now()
      WHERE id=$3 AND company_id=$4
      RETURNING id
    `, [status, finished, req.params.id, COMPANY_ID]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Sampling order not found.' });
    const saved = await pool.query(`${selectOrders} AND s.id=$2 LIMIT 1`, [COMPANY_ID, req.params.id]);
    res.json({ success: true, sampling: saved.rows[0] });
  } catch (error) {
    console.error('Update sampling production failed:', error);
    res.status(500).json({ success: false, error: 'Could not update sampling production.' });
  }
});

module.exports = router;

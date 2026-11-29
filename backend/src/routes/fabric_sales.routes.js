const express = require('express');
const { pool } = require('../db');
const { COMPANY_ID } = require('../config');
const router = express.Router();
const clean = value => value == null ? '' : String(value).trim();
const number = value => {
  if (value == null || value === '') return 0;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : 0;
};

const summarySql = [
  'SELECT o.id,o.order_no,o.order_date,o.customer_id,p.name customer_name,',
  'o.fabric_id,f.name fabric_name,o.gsm::float,o.order_quantity_kg::float,',
  'o.rate_per_kg::float,o.due_date,o.notes,COALESCE(y.planned_kg,0)::float planned_yarn_kg,',
  'COALESCE(e.purchased_kg,0)::float purchased_yarn_kg,COALESCE(e.knitted_kg,0)::float knitted_kg,',
  'COALESCE(e.dyeing_sent_kg,0)::float dyeing_sent_kg,COALESCE(e.dyeing_received_kg,0)::float dyeing_received_kg,',
  'COALESCE(e.finished_kg,0)::float finished_kg,COALESCE(e.dispatched_kg,0)::float dispatched_kg,',
  'COALESCE(r.requirements,\'[]\'::json) yarn_requirements',
  'FROM production.fabric_sales_orders o JOIN master.parties p ON p.id=o.customer_id',
  'JOIN master.fabrics f ON f.id=o.fabric_id',
  'LEFT JOIN LATERAL (SELECT SUM(planned_quantity_kg) planned_kg FROM production.fabric_sales_yarn_requirements WHERE order_id=o.id) y ON true',
  'LEFT JOIN LATERAL (SELECT',
  'SUM(quantity_kg) FILTER (WHERE event_type=\'YARN_PURCHASE\') purchased_kg,',
  'SUM(quantity_kg) FILTER (WHERE event_type=\'KNITTING\') knitted_kg,',
  'SUM(quantity_kg) FILTER (WHERE event_type=\'DYEING_SEND\') dyeing_sent_kg,',
  'SUM(quantity_kg) FILTER (WHERE event_type=\'DYEING_RECEIVE\') dyeing_received_kg,',
  'SUM(quantity_kg) FILTER (WHERE event_type=\'FINISHING\') finished_kg,',
  'SUM(quantity_kg) FILTER (WHERE event_type=\'DISPATCH\') dispatched_kg',
  'FROM production.fabric_sales_progress WHERE order_id=o.id) e ON true',
  'LEFT JOIN LATERAL (SELECT json_agg(json_build_object(\'id\',q.id,\'yarn_id\',q.yarn_id,',
  '\'yarn_name\',ym.name,\'planned_quantity_kg\',q.planned_quantity_kg,',
  '\'purchased_quantity_kg\',COALESCE(pur.quantity_kg,0)) ORDER BY ym.name) requirements',
  'FROM production.fabric_sales_yarn_requirements q JOIN master.yarns ym ON ym.id=q.yarn_id',
  'LEFT JOIN LATERAL (SELECT SUM(quantity_kg) quantity_kg FROM production.fabric_sales_progress',
  'WHERE yarn_requirement_id=q.id AND event_type=\'YARN_PURCHASE\') pur ON true WHERE q.order_id=o.id) r ON true',
  'WHERE o.company_id=$1'
].join('\n');

async function loadOrder(db, id) {
  const result = await db.query(summarySql + ' AND o.id=$2 LIMIT 1', [COMPANY_ID, id]);
  if (!result.rows.length) return null;
  const [requirements, events] = await Promise.all([
    db.query([
      'SELECT q.id,q.yarn_id,y.name yarn_name,q.planned_quantity_kg::float,',
      'COALESCE(SUM(e.quantity_kg),0)::float purchased_quantity_kg',
      'FROM production.fabric_sales_yarn_requirements q',
      'JOIN production.fabric_sales_orders o ON o.id=q.order_id AND o.company_id=$1',
      'JOIN master.yarns y ON y.id=q.yarn_id',
      'LEFT JOIN production.fabric_sales_progress e ON e.yarn_requirement_id=q.id AND e.event_type=\'YARN_PURCHASE\'',
      'WHERE q.order_id=$2 GROUP BY q.id,y.name ORDER BY y.name'
    ].join('\n'), [COMPANY_ID, id]),
    db.query([
      'SELECT e.id,e.event_type,e.event_date,e.quantity_kg::float,e.input_quantity_kg::float,',
      'e.yarn_requirement_id,e.related_event_id,e.party_id,COALESCE(p.name,\'\') party_name,',
      'e.machine_id,COALESCE(m.machine_no,\'\') machine_no,e.unit_rate::float,e.label,e.reference_no,',
      'e.color_name,e.transporter,e.vehicle_no,e.notes',
      'FROM production.fabric_sales_progress e',
      'JOIN production.fabric_sales_orders o ON o.id=e.order_id AND o.company_id=$1',
      'LEFT JOIN master.parties p ON p.id=e.party_id LEFT JOIN master.machines m ON m.id=e.machine_id',
      'WHERE e.order_id=$2 ORDER BY e.event_date DESC,e.created_at DESC'
    ].join('\n'), [COMPANY_ID, id])
  ]);
  return { ...result.rows[0], yarn_requirements: requirements.rows, events: events.rows };
}

router.get('/', async (req, res) => {
  try {
    const values = [COMPANY_ID];
    let where = '';
    const search = clean(req.query.search);
    if (search) {
      values.push('%' + search + '%');
      where = ' AND (o.order_no ILIKE $2 OR p.name ILIKE $2 OR f.name ILIKE $2)';
    }
    const result = await pool.query(summarySql + where + ' ORDER BY o.order_date DESC,o.created_at DESC', values);
    res.json({ success: true, orders: result.rows });
  } catch (error) {
    console.error('List fabric sales orders failed:', error);
    res.status(500).json({ success: false, error: 'Could not load fabric sales orders.' });
  }
});

router.get('/:id', async (req, res) => {
  try {
    const order = await loadOrder(pool, req.params.id);
    if (!order) return res.status(404).json({ success: false, error: 'Fabric sales order not found.' });
    res.json({ success: true, order });
  } catch (error) {
    console.error('Load fabric sales order failed:', error);
    res.status(500).json({ success: false, error: 'Could not load fabric sales order.' });
  }
});

router.post('/', async (req, res) => {
  const b = req.body || {};
  const customerId = clean(b.customer_id);
  const fabricId = clean(b.fabric_id);
  const gsm = number(b.gsm);
  const quantity = number(b.order_quantity_kg);
  if (!customerId || !fabricId || gsm <= 0 || quantity <= 0) {
    return res.status(400).json({ success: false, error: 'Customer, fabric, positive GSM and order quantity are required.' });
  }
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const fy = await client.query('SELECT id FROM core.financial_years WHERE company_id=$1 AND is_current AND NOT is_closed LIMIT 1', [COMPANY_ID]);
    if (!fy.rows.length) throw new Error('No open financial year exists.');
    const customer = await client.query('SELECT id FROM master.parties WHERE id=$1 AND company_id=$2 AND is_active', [customerId, COMPANY_ID]);
    if (!customer.rows.length) throw new Error('Select an active customer.');
    const fabric = await client.query('SELECT id FROM master.fabrics WHERE id=$1 AND company_id=$2 AND is_active', [fabricId, COMPANY_ID]);
    if (!fabric.rows.length) throw new Error('Select an active fabric.');
    const seq = await client.query("SELECT nextval('production.fabric_sales_order_no_seq') AS n");
    const orderNo = 'FSALE-' + String(seq.rows[0].n).padStart(6, '0');
    const saved = await client.query([
      'INSERT INTO production.fabric_sales_orders(company_id,financial_year_id,order_no,order_date,',
      'customer_id,fabric_id,gsm,order_quantity_kg,rate_per_kg,due_date,notes)',
      'VALUES($1,$2,$3,COALESCE($4::date,CURRENT_DATE),$5,$6,$7,$8,$9,NULLIF($10,\'\')::date,$11) RETURNING id'
    ].join('\n'), [
      COMPANY_ID, fy.rows[0].id, orderNo, b.order_date || null, customerId, fabricId, gsm, quantity,
      b.rate_per_kg == null || b.rate_per_kg === '' ? null : number(b.rate_per_kg),
      clean(b.due_date), clean(b.notes) || null
    ]);
    await client.query('COMMIT');
    res.status(201).json({ success: true, order: await loadOrder(pool, saved.rows[0].id) });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('Create fabric sales order failed:', error);
    res.status(400).json({ success: false, error: error.message || 'Could not create fabric sales order.' });
  } finally { client.release(); }
});

router.post('/:id/yarn-requirements', async (req, res) => {
  const yarnId = clean(req.body?.yarn_id);
  const planned = number(req.body?.planned_quantity_kg);
  if (!yarnId || planned <= 0) return res.status(400).json({ success: false, error: 'Select a yarn and enter a positive planned quantity.' });
  try {
    const order = await pool.query('SELECT id FROM production.fabric_sales_orders WHERE id=$1 AND company_id=$2', [req.params.id, COMPANY_ID]);
    if (!order.rows.length) return res.status(404).json({ success: false, error: 'Fabric sales order not found.' });
    const yarn = await pool.query('SELECT id FROM master.yarns WHERE id=$1 AND company_id=$2 AND is_active', [yarnId, COMPANY_ID]);
    if (!yarn.rows.length) throw new Error('Select an active yarn.');
    await pool.query('INSERT INTO production.fabric_sales_yarn_requirements(order_id,yarn_id,planned_quantity_kg,notes) VALUES($1,$2,$3,$4)', [
      req.params.id, yarnId, planned, clean(req.body?.notes) || null
    ]);
    res.status(201).json({ success: true, order: await loadOrder(pool, req.params.id) });
  } catch (error) {
    console.error('Add fabric sales yarn requirement failed:', error);
    res.status(error.code === '23505' ? 409 : 400).json({
      success: false,
      error: error.code === '23505' ? 'This yarn is already on the order.' : (error.message || 'Could not save yarn requirement.')
    });
  }
});

router.post('/:id/progress', async (req, res) => {
  const b = req.body || {};
  const type = clean(b.event_type).toUpperCase();
  const allowed = new Set(['YARN_PURCHASE','KNITTING','DYEING_SEND','DYEING_RECEIVE','FINISHING','DISPATCH']);
  const quantity = number(b.quantity_kg);
  const input = number(b.input_quantity_kg);
  if (!allowed.has(type) || quantity <= 0) return res.status(400).json({ success: false, error: 'Choose a stage and enter a positive quantity.' });
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const found = await client.query('SELECT * FROM production.fabric_sales_orders WHERE id=$1 AND company_id=$2 FOR UPDATE', [req.params.id, COMPANY_ID]);
    if (!found.rows.length) throw new Error('Fabric sales order not found.');
    const order = found.rows[0];
    let requirementId = null, relatedId = null, partyId = null, machineId = null;
    let label = clean(b.label) || null, reference = clean(b.reference_no) || null;
    const rate = b.unit_rate == null || b.unit_rate === '' ? null : number(b.unit_rate);
    if (type === 'YARN_PURCHASE') {
      requirementId = clean(b.yarn_requirement_id); partyId = clean(b.party_id);
      const plan = await client.query('SELECT id FROM production.fabric_sales_yarn_requirements WHERE id=$1 AND order_id=$2', [requirementId, order.id]);
      const supplier = await client.query('SELECT id FROM master.parties WHERE id=$1 AND company_id=$2 AND is_active', [partyId, COMPANY_ID]);
      if (!plan.rows.length || !supplier.rows.length) throw new Error('Select an order yarn and an active supplier.');
    }
    if (type === 'KNITTING') {
      machineId = clean(b.machine_id) || null;
      if (machineId) {
        const machine = await client.query('SELECT id FROM master.machines WHERE id=$1 AND company_id=$2 AND is_active', [machineId, COMPANY_ID]);
        if (!machine.rows.length) throw new Error('Select an active knitting machine.');
      }
    }
    if (type === 'DYEING_SEND') {
      partyId = clean(b.party_id);
      const dyer = await client.query('SELECT id FROM master.parties WHERE id=$1 AND company_id=$2 AND is_active', [partyId, COMPANY_ID]);
      if (!dyer.rows.length) throw new Error('Select an active dyeing party.');
      const available = await client.query([
        "SELECT COALESCE(SUM(quantity_kg) FILTER (WHERE event_type='KNITTING'),0)",
        "- COALESCE(SUM(quantity_kg) FILTER (WHERE event_type='DYEING_SEND'),0) kg",
        'FROM production.fabric_sales_progress WHERE order_id=$1'
      ].join('\n'), [order.id]);
      if (quantity > number(available.rows[0].kg) + 0.0001) throw new Error('Dyeing quantity exceeds knitted fabric not yet sent.');
    }
    if (type === 'DYEING_RECEIVE') {
      relatedId = clean(b.related_event_id);
      const send = await client.query("SELECT id,quantity_kg FROM production.fabric_sales_progress WHERE id=$1 AND order_id=$2 AND event_type='DYEING_SEND' FOR UPDATE", [relatedId, order.id]);
      const received = await client.query("SELECT COALESCE(SUM(quantity_kg),0) kg FROM production.fabric_sales_progress WHERE related_event_id=$1 AND event_type='DYEING_RECEIVE'", [relatedId]);
      if (!send.rows.length || quantity > number(send.rows[0].quantity_kg) - number(received.rows[0].kg) + 0.0001) {
        throw new Error('Dyeing receipt exceeds the outstanding quantity on that challan.');
      }
      label = label || 'Dyeing received';
    }
    if (type === 'FINISHING') {
      if (input <= 0 || quantity > input) throw new Error('Enter finishing input and an output quantity no greater than the input.');
      const available = await client.query([
        "SELECT COALESCE(SUM(quantity_kg) FILTER (WHERE event_type='DYEING_RECEIVE'),0)",
        "- COALESCE(SUM(input_quantity_kg) FILTER (WHERE event_type='FINISHING'),0) kg",
        'FROM production.fabric_sales_progress WHERE order_id=$1'
      ].join('\n'), [order.id]);
      if (input > number(available.rows[0].kg) + 0.0001) throw new Error('Finishing input exceeds dyed fabric available.');
    }
    if (type === 'DISPATCH') {
      const available = await client.query([
        "SELECT COALESCE(SUM(quantity_kg) FILTER (WHERE event_type='FINISHING'),0)",
        "- COALESCE(SUM(quantity_kg) FILTER (WHERE event_type='DISPATCH'),0) kg",
        'FROM production.fabric_sales_progress WHERE order_id=$1'
      ].join('\n'), [order.id]);
      if (quantity > number(available.rows[0].kg) + 0.0001) throw new Error('Dispatch quantity exceeds finished fabric available.');
      if (!reference) {
        const seq = await client.query("SELECT nextval('production.fabric_sales_dispatch_no_seq') AS n");
        reference = 'FSD-' + String(seq.rows[0].n).padStart(6, '0');
      }
    }
    const saved = await client.query([
      'INSERT INTO production.fabric_sales_progress(order_id,event_type,event_date,quantity_kg,input_quantity_kg,',
      'yarn_requirement_id,related_event_id,party_id,machine_id,unit_rate,label,reference_no,color_name,',
      'transporter,vehicle_no,notes)',
      'VALUES($1,$2,COALESCE($3::date,CURRENT_DATE),$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16) RETURNING id'
    ].join('\n'), [
      order.id, type, b.event_date || null, quantity, type === 'FINISHING' ? input : null,
      requirementId, relatedId, partyId, machineId, rate, label, reference,
      clean(b.color_name) || null, clean(b.transporter) || null, clean(b.vehicle_no) || null, clean(b.notes) || null
    ]);
    await client.query('COMMIT');
    res.status(201).json({ success: true, event_id: saved.rows[0].id, order: await loadOrder(pool, order.id) });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('Record fabric sales progress failed:', error);
    res.status(400).json({ success: false, error: error.message || 'Could not record order progress.' });
  } finally { client.release(); }
});

module.exports = router;

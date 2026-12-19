const express = require('express');
const { pool } = require('../db');
const router = express.Router();
const { COMPANY_ID } = require('../config');

function dateRange(req) {
  const valid = value => /^\d{4}-\d{2}-\d{2}$/.test(String(value || ''));
  const from = valid(req.query.from) ? req.query.from : null;
  const to = valid(req.query.to) ? req.query.to : null;
  return [from, to];
}

router.get('/overview', async (_req, res) => {
  try {
    const result = await pool.query(`
      SELECT
        COALESCE(SUM(r.net_weight_kg) FILTER (WHERE fp.production_date=CURRENT_DATE),0)::float AS production_today_kg,
        COALESCE(SUM(r.net_weight_kg),0)::float AS production_month_kg
      FROM production.fabric_production fp
      JOIN production.fabric_production_rolls r ON r.production_id=fp.id
      WHERE fp.company_id=$1 AND fp.status='POSTED'
        AND fp.production_date >= date_trunc('month',CURRENT_DATE)::date
        AND fp.production_date < (date_trunc('month',CURRENT_DATE)+INTERVAL '1 month')::date
    `, [COMPANY_ID]);
    const ops = await pool.query(`
      SELECT
        (SELECT COUNT(*)::int FROM jobwork.job_orders WHERE company_id=$1 AND status IN ('OPEN','RUNNING','PAUSED','YARN_REQUIRED')) AS open_jobs,
        (SELECT COALESCE(SUM(quantity_kg),0)::float FROM jobwork.fabric_lots WHERE company_id=$1 AND status='AVAILABLE') AS available_fabric_kg
    `, [COMPANY_ID]);
    res.json({success:true,summary:{...result.rows[0],...ops.rows[0]}});
  } catch (error) {
    console.error('Load report overview failed:',error);
    res.status(500).json({success:false,error:'Failed to load report summary'});
  }
});

router.get('/production', async (req, res) => {
  try {
    const [from,to] = dateRange(req);
    const result = await pool.query(`
      SELECT fp.production_date,fp.production_no,j.job_no,p.name party_name,
        f.name fabric_name,m.machine_no,COUNT(r.id)::int roll_count,
        COALESCE(SUM(r.net_weight_kg),0)::float quantity_kg,
        COALESCE(SUM(r.meters),0)::float meters
      FROM production.fabric_production fp
      JOIN production.fabric_production_rolls r ON r.production_id=fp.id
      LEFT JOIN jobwork.job_orders j ON j.id=fp.job_order_id
      LEFT JOIN master.parties p ON p.id=j.party_id
      LEFT JOIN master.fabrics f ON f.id=j.fabric_id
      LEFT JOIN master.machines m ON m.id=fp.machine_id
      WHERE fp.company_id=$1 AND fp.status='POSTED'
        AND ($2::date IS NULL OR fp.production_date >= $2::date)
        AND ($3::date IS NULL OR fp.production_date <= $3::date)
      GROUP BY fp.id,fp.production_date,fp.production_no,j.job_no,p.name,f.name,m.machine_no
      ORDER BY fp.production_date DESC,fp.production_no DESC
      LIMIT 1000
    `,[COMPANY_ID,from,to]);
    res.json({success:true,rows:result.rows});
  } catch (error) {
    console.error('Load production report failed:',error);
    res.status(500).json({success:false,error:'Failed to load production report'});
  }
});

router.get('/jobs', async (_req,res) => {
  try {
    const result=await pool.query(`
      SELECT j.job_no,j.job_date,p.name party_name,f.name fabric_name,j.status,
        j.order_quantity_kg::float target_kg,COALESCE(prod.produced_kg,0)::float produced_kg,
        GREATEST(j.order_quantity_kg-COALESCE(prod.produced_kg,0),0)::float remaining_kg
      FROM jobwork.job_orders j
      LEFT JOIN master.parties p ON p.id=j.party_id
      LEFT JOIN master.fabrics f ON f.id=j.fabric_id
      LEFT JOIN (SELECT fp.job_order_id,SUM(r.net_weight_kg) produced_kg
        FROM production.fabric_production fp JOIN production.fabric_production_rolls r ON r.production_id=fp.id
        WHERE fp.company_id=$1 AND fp.status='POSTED' GROUP BY fp.job_order_id) prod ON prod.job_order_id=j.id
      WHERE j.company_id=$1
      ORDER BY j.job_date DESC,j.job_no DESC LIMIT 1000
    `,[COMPANY_ID]);
    res.json({success:true,rows:result.rows});
  } catch(error) {
    console.error('Load job report failed:',error);
    res.status(500).json({success:false,error:'Failed to load job report'});
  }
});

router.get('/fabric-stock', async (_req,res) => {
  try {
    const result=await pool.query(`
      SELECT l.lot_no,j.job_no,p.name party_name,f.name fabric_name,
        l.quantity_kg::float quantity_kg,l.status,l.created_at::date received_date
      FROM jobwork.fabric_lots l
      JOIN jobwork.job_orders j ON j.id=l.job_order_id
      JOIN master.parties p ON p.id=j.party_id
      LEFT JOIN master.fabrics f ON f.id=j.fabric_id
      WHERE l.company_id=$1 AND l.status='AVAILABLE'
      ORDER BY l.created_at DESC,l.lot_no LIMIT 2000
    `,[COMPANY_ID]);
    res.json({success:true,rows:result.rows});
  } catch(error) {
    console.error('Load fabric stock report failed:',error);
    res.status(500).json({success:false,error:'Failed to load fabric stock report'});
  }
});

async function loadYarnReceiptReport(req, res, orderBy) {
  const [from, to] = dateRange(req);
  const validUuid = value => /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(String(value || ''));
  const partyId = validUuid(req.query.party_id) ? req.query.party_id : null;
  const yarnId = validUuid(req.query.yarn_id) ? req.query.yarn_id : null;
  const searchText = String(req.query.search || '').trim().slice(0, 100);
  const search = searchText ? `%${searchText}%` : null;
  const sort = orderBy === 'party'
    ? 'party_name ASC, r.receipt_date DESC, r.receipt_no DESC, y.code ASC'
    : 'y.code ASC, y.name ASC, color_name ASC, r.receipt_date DESC, r.receipt_no DESC';
  try {
    const result = await pool.query(`
      SELECT r.receipt_date::date AS receipt_date, r.receipt_no,
        COALESCE(p.name, '') AS party_name,
        COALESCE(sp.name, '') AS supplier_name,
        COALESCE(op.name, '') AS stock_owner_name,
        y.code AS yarn_code, y.name AS yarn_name,
        COALESCE(c.name, '') AS color_name,
        yl.lot_no, COALESCE(yl.supplier_lot_no, '') AS supplier_lot_no,
        rl.quantity::float AS quantity_kg,
        rl.unit_rate::float AS unit_rate,
        (rl.quantity * rl.unit_rate)::float AS amount,
        COALESCE(rl.box_count, 0)::int AS box_count,
        COALESCE(r.bill_no, '') AS bill_no,
        COALESCE(r.challan_no, '') AS challan_no,
        COALESCE(r.reference_no, '') AS reference_no,
        COALESCE(loc.name, '') AS location_name
      FROM inventory.yarn_receipts r
      JOIN inventory.yarn_receipt_lines rl ON rl.receipt_id = r.id
      JOIN master.yarn_lots yl ON yl.id = rl.yarn_lot_id
      JOIN master.yarns y ON y.id = yl.yarn_id
      LEFT JOIN master.parties p ON p.id = r.party_id
      LEFT JOIN master.parties sp ON sp.id = yl.supplier_party_id
      LEFT JOIN master.parties op ON op.id = yl.stock_owner_party_id
      LEFT JOIN master.colors c ON c.id = yl.color_id
      LEFT JOIN master.locations loc ON loc.id = r.location_id
      WHERE r.company_id = $1 AND r.financial_year_id = $2 AND r.status = 'POSTED'
        AND ($3::date IS NULL OR r.receipt_date >= $3::date)
        AND ($4::date IS NULL OR r.receipt_date <= $4::date)
        AND ($5::uuid IS NULL OR r.party_id = $5 OR yl.supplier_party_id = $5 OR yl.stock_owner_party_id = $5)
        AND ($6::uuid IS NULL OR yl.yarn_id = $6)
        AND ($7::text IS NULL OR concat_ws(' ', r.receipt_no, r.bill_no, r.challan_no,
          r.reference_no, p.name, sp.name, op.name, y.code, y.name, c.name,
          yl.lot_no, yl.supplier_lot_no) ILIKE $7)
      ORDER BY ${sort}
      LIMIT 5000
    `, [COMPANY_ID, req.financialYearId, from, to, partyId, yarnId, search]);
    res.json({ success: true, rows: result.rows });
  } catch (error) {
    console.error(`Load yarn ${orderBy} report failed:`, error);
    res.status(500).json({ success: false, error: `Failed to load yarn ${orderBy} report` });
  }
}

router.get('/yarn-party', (req, res) => loadYarnReceiptReport(req, res, 'party'));
router.get('/yarn-item', (req, res) => loadYarnReceiptReport(req, res, 'item'));
module.exports=router;

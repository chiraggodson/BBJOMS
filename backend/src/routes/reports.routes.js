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
  const search = searchText ? '%' + searchText + '%' : null;
  const sort = orderBy === 'party'
    ? 'party_name ASC, receipt_date DESC, receipt_no DESC, yarn_code ASC'
    : 'yarn_code ASC, yarn_name ASC, color_name ASC, receipt_date DESC, receipt_no DESC';
  try {
    const result = await pool.query(`
      WITH report_rows AS (
        SELECT r.receipt_date::date AS receipt_date, r.receipt_no::text AS receipt_no,
          r.party_id, COALESCE(p.name, '') AS party_name,
          COALESCE(sp.name, '') AS supplier_name,
          COALESCE(op.name, '') AS stock_owner_name,
          y.code::text AS yarn_code, y.name::text AS yarn_name,
          COALESCE(c.name, '') AS color_name,
          yl.lot_no::text AS lot_no, COALESCE(yl.supplier_lot_no, '') AS supplier_lot_no,
          rl.quantity::float AS quantity_kg, rl.unit_rate::float AS unit_rate,
          (rl.quantity * rl.unit_rate)::float AS amount,
          COALESCE(rl.box_count, 0)::float AS box_count,
          COALESCE(r.bill_no, '') AS bill_no,
          COALESCE(r.challan_no, '') AS challan_no,
          COALESCE(r.reference_no, '') AS reference_no,
          COALESCE(loc.name, '') AS location_name,
          'LIVE'::text AS record_source, 'YARN_RECEIPT'::text AS record_type,
          COALESCE(p.name, '') AS matched_party_name,
          ''::text AS source_sheet, NULL::int AS source_row,
          ARRAY_REMOVE(ARRAY[r.party_id, yl.supplier_party_id, yl.stock_owner_party_id], NULL::uuid) AS party_ids,
          yl.yarn_id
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

        UNION ALL

        SELECT r.transaction_date AS receipt_date,
          COALESCE(po.po_no, r.challan_no, r.sheet_name || ':' || r.source_row::text) AS receipt_no,
          pm.party_id, COALESCE(mp.name, r.counterparty_name, '') AS party_name,
          CASE WHEN r.record_type='YARN_PURCHASE' THEN r.counterparty_name ELSE '' END AS supplier_name,
          ''::text AS stock_owner_name,
          COALESCE(r.yarn_count, '') AS yarn_code,
          COALESCE(r.invoice_item, r.yarn_count, '') AS yarn_name,
          COALESCE(r.shade, '') AS color_name,
          COALESCE(r.lot_no, '') AS lot_no, ''::text AS supplier_lot_no,
          r.quantity_kg::float AS quantity_kg, r.rate::float AS unit_rate,
          COALESCE(r.subtotal, r.total_amount, r.quantity_kg * r.rate)::float AS amount,
          COALESCE(r.box_count, 0)::float AS box_count,
          ''::text AS bill_no, COALESCE(r.challan_no, '') AS challan_no,
          COALESCE(po.po_no, '') AS reference_no, ''::text AS location_name,
          'HISTORICAL'::text AS record_source, r.record_type,
          COALESCE(mp.name, '') AS matched_party_name,
          r.sheet_name AS source_sheet, r.source_row,
          ARRAY_REMOVE(ARRAY[pm.party_id], NULL::uuid) AS party_ids,
          NULL::uuid AS yarn_id
        FROM imports.yarn_fabric_statement_rows r
        LEFT JOIN imports.yarn_fabric_purchase_orders po ON po.id=r.purchase_order_id
        LEFT JOIN imports.yarn_fabric_party_matches pm
          ON pm.company_id=r.company_id AND pm.financial_year_id=r.financial_year_id
          AND pm.normalized_source_name=lower(trim(regexp_replace(r.counterparty_name, '[[:space:]]+', ' ', 'g')))
        LEFT JOIN master.parties mp ON mp.id=pm.party_id AND mp.company_id=r.company_id
        WHERE r.company_id=$1 AND r.financial_year_id=$2
          AND r.record_type IN ('YARN_PURCHASE','YARN_SENT','YARN_RETURN')
      )
      SELECT receipt_date, receipt_no, party_id::text AS party_id, party_name,
        supplier_name, stock_owner_name, yarn_code, yarn_name, color_name,
        lot_no, supplier_lot_no, quantity_kg, unit_rate, amount, box_count,
        bill_no, challan_no, reference_no, location_name, record_source,
        record_type, matched_party_name, source_sheet, source_row
      FROM report_rows
      WHERE ($3::date IS NULL OR receipt_date >= $3::date)
        AND ($4::date IS NULL OR receipt_date <= $4::date)
        AND ($5::uuid IS NULL OR $5::uuid = ANY(party_ids))
        AND ($6::uuid IS NULL OR yarn_id = $6::uuid)
        AND ($7::text IS NULL OR concat_ws(' ', receipt_no, party_name, supplier_name,
          stock_owner_name, yarn_code, yarn_name, color_name, lot_no, supplier_lot_no,
          bill_no, challan_no, reference_no, record_type, record_source, source_sheet) ILIKE $7)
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

router.get('/historical-statement', async (req, res) => {
  try {
    const [from, to] = dateRange(req);
    const allowedTypes = new Set(['YARN_PURCHASE','YARN_SENT','YARN_RETURN','FABRIC_SENT','FABRIC_RECEIVED']);
    const recordType = allowedTypes.has(String(req.query.type || '')) ? String(req.query.type) : null;
    const searchText = String(req.query.search || '').trim().slice(0, 100);
    const search = searchText ? '%' + searchText + '%' : null;
    const result = await pool.query(`
      SELECT r.transaction_date, r.record_type, r.counterparty_name,
        po.po_no, r.challan_no, r.yarn_count, r.shade, r.lot_no,
        COALESCE(pm.party_id::text, '') AS matched_party_id,
        COALESCE(mp.name, '') AS matched_party_name,
        r.box_count::float AS box_count, r.program, r.fabric_item,
        r.roll_count::float AS roll_count, r.quantity_kg::float AS quantity_kg,
        r.invoice_item, r.invoice_qty::float AS invoice_qty,
        r.rate::float AS rate, r.subtotal::float AS subtotal,
        r.gst_amount::float AS gst_amount, r.total_amount::float AS total_amount,
        r.billing_status, r.sheet_name, r.source_section, r.source_row
      FROM imports.yarn_fabric_statement_rows r
      LEFT JOIN imports.yarn_fabric_purchase_orders po ON po.id = r.purchase_order_id
      LEFT JOIN imports.yarn_fabric_party_matches pm
        ON pm.company_id=r.company_id AND pm.financial_year_id=r.financial_year_id
        AND pm.normalized_source_name=lower(trim(regexp_replace(r.counterparty_name, '[[:space:]]+', ' ', 'g')))
      LEFT JOIN master.parties mp ON mp.id=pm.party_id AND mp.company_id=r.company_id
      WHERE r.company_id=$1 AND r.financial_year_id=$2
        AND ($3::date IS NULL OR r.transaction_date >= $3::date)
        AND ($4::date IS NULL OR r.transaction_date <= $4::date)
        AND ($5::text IS NULL OR r.record_type=$5)
        AND ($6::text IS NULL OR concat_ws(' ', r.counterparty_name, po.po_no,
          r.challan_no, r.yarn_count, r.shade, r.lot_no, r.program, r.fabric_item,
          r.invoice_item, r.sheet_name, r.source_section, r.billing_status) ILIKE $6)
      ORDER BY r.transaction_date DESC, r.record_type, r.counterparty_name, r.sheet_name, r.source_row
      LIMIT 5000
    `, [COMPANY_ID, req.financialYearId, from, to, recordType, search]);
    res.json({ success: true, rows: result.rows });
  } catch (error) {
    console.error('Load historical yarn/fabric statement report failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load historical statement report' });
  }
});

router.get('/historical-po', async (req, res) => {
  try {
    const [from, to] = dateRange(req);
    const searchText = String(req.query.search || '').trim().slice(0, 100);
    const search = searchText ? '%' + searchText + '%' : null;
    const result = await pool.query(`
      SELECT po.po_no, po.po_date, po.supplier_name,
        po.supplier_challan_no, po.line_count, po.quantity_kg::float AS po_quantity_kg,
        po.total_amount::float AS po_total_amount, po.source_sheet,
        r.counterparty_name, COALESCE(pm.party_id::text, '') AS matched_party_id,
        COALESCE(mp.name, '') AS matched_party_name, r.yarn_count, r.shade, r.lot_no,
        r.box_count::float AS box_count, r.quantity_kg::float AS quantity_kg,
        r.invoice_item, r.invoice_qty::float AS invoice_qty,
        r.rate::float AS rate, r.subtotal::float AS subtotal,
        r.gst_amount::float AS gst_amount, r.total_amount::float AS total_amount,
        r.challan_no, r.sheet_name, r.source_row
      FROM imports.yarn_fabric_purchase_orders po
      JOIN imports.yarn_fabric_statement_rows r ON r.purchase_order_id=po.id
      LEFT JOIN imports.yarn_fabric_party_matches pm
        ON pm.company_id=r.company_id AND pm.financial_year_id=r.financial_year_id
        AND pm.normalized_source_name=lower(trim(regexp_replace(r.counterparty_name, '[[:space:]]+', ' ', 'g')))
      LEFT JOIN master.parties mp ON mp.id=pm.party_id AND mp.company_id=r.company_id
      WHERE r.company_id=$1 AND r.financial_year_id=$2
        AND r.record_type='YARN_PURCHASE'
        AND ($3::date IS NULL OR po.po_date >= $3::date)
        AND ($4::date IS NULL OR po.po_date <= $4::date)
        AND ($5::text IS NULL OR concat_ws(' ', po.po_no, po.supplier_name,
          po.supplier_challan_no, po.source_sheet, r.yarn_count, r.shade,
          r.lot_no, r.invoice_item, r.challan_no) ILIKE $5)
      ORDER BY po.po_date DESC, po.po_no, r.source_row
      LIMIT 5000
    `, [COMPANY_ID, req.financialYearId, from, to, search]);
    res.json({ success: true, rows: result.rows });
  } catch (error) {
    console.error('Load historical PO report failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load historical PO report' });
  }
});

router.get('/historical-summary', async (req, res) => {
  try {
    const [from, to] = dateRange(req);
    const searchText = String(req.query.search || '').trim().slice(0, 100);
    const search = searchText ? '%' + searchText + '%' : null;
    const result = await pool.query(`
      SELECT s.report_month, s.sheet_name,
        s.opening_yarn_balance_kg::float AS opening_yarn_balance_kg,
        s.opening_fabric_balance_kg::float AS opening_fabric_balance_kg,
        s.receipt_kg::float AS receipt_kg, s.yarn_sent_kg::float AS yarn_sent_kg,
        s.fabric_sent_kg::float AS fabric_sent_kg,
        s.fabric_received_kg::float AS fabric_received_kg,
        s.fabric_dish_kg::float AS fabric_dish_kg,
        s.yarn_return_kg::float AS yarn_return_kg,
        s.shortage_kg::float AS shortage_kg, s.balance_kg::float AS balance_kg,
        s.source_row
      FROM imports.yarn_fabric_statement_summaries s
      WHERE s.company_id=$1 AND s.financial_year_id=$2
        AND ($3::date IS NULL OR s.report_month >= date_trunc('month',$3::date)::date)
        AND ($4::date IS NULL OR s.report_month <= date_trunc('month',$4::date)::date)
        AND ($5::text IS NULL OR s.sheet_name ILIKE $5)
      ORDER BY s.report_month DESC, s.sheet_name, s.source_row
      LIMIT 5000
    `, [COMPANY_ID, req.financialYearId, from, to, search]);
    res.json({ success: true, rows: result.rows });
  } catch (error) {
    console.error('Load historical workbook summary report failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load historical workbook summary report' });
  }
});


router.get('/historical-party-match', async (req, res) => {
  try {
    const searchText = String(req.query.search || '').trim().slice(0, 100);
    const search = searchText ? '%' + searchText + '%' : null;
    const result = await pool.query(`
      WITH normalized_rows AS (
        SELECT counterparty_name,
          lower(trim(regexp_replace(counterparty_name, '[[:space:]]+', ' ', 'g'))) AS normalized_source_name,
          record_type
        FROM imports.yarn_fabric_statement_rows
        WHERE company_id=$1 AND financial_year_id=$2
      ), source_names AS (
        SELECT normalized_source_name, MIN(counterparty_name) AS source_name,
          COUNT(*)::int AS transaction_count,
          COUNT(*) FILTER (WHERE record_type='YARN_PURCHASE')::int AS yarn_purchase_count,
          COUNT(*) FILTER (WHERE record_type='YARN_SENT')::int AS yarn_sent_count,
          COUNT(*) FILTER (WHERE record_type='YARN_RETURN')::int AS yarn_return_count,
          COUNT(*) FILTER (WHERE record_type='FABRIC_SENT')::int AS fabric_sent_count,
          COUNT(*) FILTER (WHERE record_type='FABRIC_RECEIVED')::int AS fabric_received_count
        FROM normalized_rows
        GROUP BY normalized_source_name
      )
      SELECT n.source_name, n.transaction_count, n.yarn_purchase_count,
        n.yarn_sent_count, n.yarn_return_count, n.fabric_sent_count,
        n.fabric_received_count, COALESCE(m.party_id::text, '') AS party_id,
        COALESCE(p.name, '') AS party_name
      FROM source_names n
      LEFT JOIN imports.yarn_fabric_party_matches m
        ON m.company_id=$1 AND m.financial_year_id=$2
        AND m.normalized_source_name=n.normalized_source_name
      LEFT JOIN master.parties p ON p.id=m.party_id AND p.company_id=$1
      WHERE ($3::text IS NULL OR concat_ws(' ', n.source_name, p.name) ILIKE $3)
      ORDER BY n.normalized_source_name
      LIMIT 5000
    `, [COMPANY_ID, req.financialYearId, search]);
    res.json({ success: true, rows: result.rows });
  } catch (error) {
    console.error('Load historical party match report failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load historical party matches' });
  }
});

router.put('/historical-party-match', async (req, res) => {
  const sourceName = typeof req.body?.sourceName === 'string' ? req.body.sourceName.trim().slice(0, 250) : '';
  const partyId = typeof req.body?.partyId === 'string' ? req.body.partyId.trim() : '';
  const normalizedSourceName = sourceName.toLowerCase().replace(/\s+/g, ' ');
  const validUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(partyId);
  if (!sourceName || !normalizedSourceName) {
    return res.status(400).json({ success: false, error: 'A workbook party name is required.' });
  }

  try {
    const source = await pool.query(`
      SELECT 1 FROM imports.yarn_fabric_statement_rows
      WHERE company_id=$1 AND financial_year_id=$2
        AND lower(trim(regexp_replace(counterparty_name, '[[:space:]]+', ' ', 'g')))=$3
      LIMIT 1
    `, [COMPANY_ID, req.financialYearId, normalizedSourceName]);
    if (!source.rows.length) {
      return res.status(404).json({ success: false, error: 'Workbook party name not found.' });
    }

    if (!partyId) {
      await pool.query(`
        DELETE FROM imports.yarn_fabric_party_matches
        WHERE company_id=$1 AND financial_year_id=$2 AND normalized_source_name=$3
      `, [COMPANY_ID, req.financialYearId, normalizedSourceName]);
      return res.json({ success: true, matched: false });
    }
    if (!validUuid) {
      return res.status(400).json({ success: false, error: 'Select a valid party.' });
    }

    const party = await pool.query(`
      SELECT id FROM master.parties
      WHERE id=$1 AND company_id=$2
    `, [partyId, COMPANY_ID]);
    if (!party.rows.length) {
      return res.status(404).json({ success: false, error: 'Party not found.' });
    }

    const result = await pool.query(`
      INSERT INTO imports.yarn_fabric_party_matches(
        company_id, financial_year_id, source_name, normalized_source_name,
        party_id, matched_by, matched_at, updated_at
      )
      VALUES ($1,$2,$3,$4,$5,$6,NOW(),NOW())
      ON CONFLICT (company_id, financial_year_id, normalized_source_name)
      DO UPDATE SET source_name=EXCLUDED.source_name, party_id=EXCLUDED.party_id,
        matched_by=EXCLUDED.matched_by, matched_at=NOW(), updated_at=NOW()
      RETURNING party_id::text
    `, [COMPANY_ID, req.financialYearId, sourceName, normalizedSourceName, partyId, req.user?.id || null]);
    res.json({ success: true, matched: true, partyId: result.rows[0].party_id });
  } catch (error) {
    console.error('Save historical party match failed:', error);
    res.status(500).json({ success: false, error: 'Failed to save historical party match' });
  }
});

module.exports=router;

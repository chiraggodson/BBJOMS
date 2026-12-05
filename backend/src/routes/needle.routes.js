const express = require('express');
const router = express.Router();
const { pool } = require('../db');
const { COMPANY_ID } = require('../config');

router.get('/', async (_req, res) => {
  try {
    const result = await pool.query(
      `SELECT id, company_name, name, butt_no, available_quantity, description
       FROM inventory.needles WHERE company_id=$1 AND is_active=TRUE ORDER BY company_name, name, butt_no`,
      [COMPANY_ID],
    );
    res.json({ success: true, needles: result.rows });
  } catch (error) {
    console.error('Get needles failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load needles' });
  }
});

router.post('/', async (req, res) => {
  const name = String(req.body?.name ?? '').trim();
  const companyName = String(req.body?.company_name ?? '').trim();
  const buttNo = String(req.body?.butt_no ?? '').trim();
  const availableQuantity = Number(req.body?.available_quantity ?? 0);
  const description = String(req.body?.description ?? '').trim();
  if (!name) return res.status(400).json({ success: false, error: 'Needle name is required' });
  if (!companyName) return res.status(400).json({ success: false, error: 'Company name is required' });
  if (!Number.isInteger(availableQuantity) || availableQuantity < 0) return res.status(400).json({ success: false, error: 'Available inventory must be a whole number zero or greater' });
  try {
    const result = await pool.query(
      `INSERT INTO inventory.needles(company_id,company_name,name,butt_no,available_quantity,description)
       VALUES($1,$2,$3,$4,$5,$6)
       RETURNING id,company_name,name,butt_no,available_quantity,description`,
      [COMPANY_ID, companyName, name, buttNo, availableQuantity, description],
    );
    res.status(201).json({ success: true, needle: result.rows[0] });
  } catch (error) {
    if (error.code === '23505') return res.status(409).json({ success: false, error: 'This needle is already in inventory' });
    console.error('Create needle failed:', error);
    res.status(500).json({ success: false, error: 'Failed to add needle' });
  }
});

router.put('/:id', async (req, res) => {
  const name = String(req.body?.name ?? '').trim();
  const companyName = String(req.body?.company_name ?? '').trim();
  const buttNo = String(req.body?.butt_no ?? '').trim();
  const availableQuantity = Number(req.body?.available_quantity ?? 0);
  if (!name) return res.status(400).json({ success: false, error: 'Needle name is required' });
  if (!companyName) return res.status(400).json({ success: false, error: 'Company name is required' });
  if (!Number.isInteger(availableQuantity) || availableQuantity < 0) return res.status(400).json({ success: false, error: 'Available inventory must be a whole number zero or greater' });
  try {
    const result = await pool.query(
      `UPDATE inventory.needles SET company_name=$1,name=$2,butt_no=$3,available_quantity=$4,updated_at=NOW()
       WHERE id=$5 AND company_id=$6 AND is_active=TRUE
       RETURNING id,company_name,name,butt_no,available_quantity,description`,
      [companyName, name, buttNo, availableQuantity, req.params.id, COMPANY_ID],
    );
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Needle not found' });
    res.json({ success: true, needle: result.rows[0] });
  } catch (error) {
    if (error.code === '23505') return res.status(409).json({ success: false, error: 'This company, needle name and butt number already exist' });
    console.error('Update needle failed:', error);
    res.status(500).json({ success: false, error: 'Failed to update needle' });
  }
});

module.exports = router;

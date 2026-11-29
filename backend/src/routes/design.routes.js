const express = require('express');
const fs = require('fs/promises');
const path = require('path');
const crypto = require('crypto');
const router = express.Router();
const { pool } = require('../db');
const { COMPANY_ID } = require('../config');

const storageRoot = path.join(__dirname, '..', '..', 'storage', 'designs');
const MAX_DESIGN_BYTES = 24 * 1024 * 1024;
const MAX_PREVIEW_BYTES = 5 * 1024 * 1024;
const PREVIEW_TYPES = new Set(['image/png', 'image/jpeg', 'image/webp', 'image/gif']);

function safeName(value, fallback) {
  const name = path.basename(String(value || fallback)).replace(/[\r\n"\\]/g, '_').trim();
  return name || fallback;
}

function decodeUpload(input, maxBytes, label) {
  if (!input || typeof input.data !== 'string' || !input.data) {
    throw new Error(`${label} is required`);
  }
  const bytes = Buffer.from(input.data, 'base64');
  if (!bytes.length || bytes.length > maxBytes) throw new Error(`${label} must be under ${Math.round(maxBytes / 1024 / 1024)} MB`);
  if (bytes.toString('base64').replace(/=+$/, '') !== input.data.replace(/=+$/, '')) throw new Error(`${label} is not valid base64`);
  return bytes;
}

function selectDesignSql(where) {
  return `SELECT d.id, d.design_no, d.name, d.notes, d.machine_type,
    d.knit_category_id, kc.name AS knit_category_name, d.combined_file_name,
    d.combined_file_size, d.preview_file_name, d.created_at, d.updated_at
    FROM master.designs d
    JOIN master.design_knit_categories kc
      ON kc.id=d.knit_category_id AND kc.company_id=d.company_id
    WHERE ${where}`;
}

const JACQUARD_TYPES = new Set(['SINKER_JACQ', 'INTERLOCK_JACQ']);

router.get('/categories', async (req, res) => {
  const machineType = String(req.query.machine_type || '').trim().toUpperCase();
  try {
    const result = machineType
      ? await pool.query(`SELECT id, machine_type, name, created_at FROM master.design_knit_categories WHERE company_id=$1 AND machine_type=$2 ORDER BY name`, [COMPANY_ID, machineType])
      : await pool.query(`SELECT id, machine_type, name, created_at FROM master.design_knit_categories WHERE company_id=$1 ORDER BY machine_type, name`, [COMPANY_ID]);
    res.json({ success: true, categories: result.rows.map(row => ({ ...row, id: String(row.id) })) });
  } catch (error) {
    console.error('Get design knit categories failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load knit types' });
  }
});

router.post('/categories', async (req, res) => {
  const machineType = String(req.body?.machine_type || '').trim().toUpperCase();
  const name = String(req.body?.name || '').trim();
  if (!JACQUARD_TYPES.has(machineType)) return res.status(400).json({ success: false, error: 'Choose Sinker Jacquard or Interlock Jacquard' });
  if (!name) return res.status(400).json({ success: false, error: 'Knit type name is required' });
  try {
    const result = await pool.query(`
      INSERT INTO master.design_knit_categories(company_id, machine_type, name)
      VALUES($1,$2,$3)
      RETURNING id, machine_type, name, created_at
    `, [COMPANY_ID, machineType, name]);
    res.status(201).json({ success: true, category: { ...result.rows[0], id: String(result.rows[0].id) } });
  } catch (error) {
    if (error.code === '23505') return res.status(409).json({ success: false, error: `Knit type "${name}" already exists in this group` });
    console.error('Create knit type failed:', error);
    res.status(500).json({ success: false, error: 'Failed to create knit type' });
  }
});

router.get('/', async (req, res) => {
  const values = [COMPANY_ID];
  const conditions = ['d.company_id=$1'];
  const machineType = String(req.query.machine_type || '').trim().toUpperCase();
  const categoryId = String(req.query.knit_category_id || '').trim();
  if (machineType && JACQUARD_TYPES.has(machineType)) {
    values.push(machineType);
    conditions.push(`d.machine_type=$${values.length}`);
  }
  if (categoryId) {
    values.push(categoryId);
    conditions.push(`d.knit_category_id=$${values.length}`);
  }
  try {
    const result = await pool.query(`${selectDesignSql(conditions.join(' AND '))} ORDER BY d.created_at DESC, d.design_no`, values);
    res.json({ success: true, designs: result.rows.map(row => ({ ...row, id: String(row.id), combined_file_size: Number(row.combined_file_size) })) });
  } catch (error) {
    console.error('Get designs failed:', error);
    res.status(500).json({ success: false, error: 'Failed to load designs' });
  }
});

router.post('/', async (req, res) => {
  const designNo = String(req.body?.design_no || '').trim();
  const name = String(req.body?.name || '').trim();
  const notes = String(req.body?.notes || '').trim();
  const machineType = String(req.body?.machine_type || '').trim().toUpperCase();
  const knitCategoryId = String(req.body?.knit_category_id || '').trim();
  let combinedBytes;
  let previewBytes;
  let previewType;
  try {
    if (!designNo) return res.status(400).json({ success: false, error: 'Design number is required' });
    if (!JACQUARD_TYPES.has(machineType)) return res.status(400).json({ success: false, error: 'Choose Sinker Jacquard or Interlock Jacquard' });
    if (!knitCategoryId) return res.status(400).json({ success: false, error: 'Choose a knit type' });
    const category = await pool.query('SELECT id, name FROM master.design_knit_categories WHERE id=$1 AND company_id=$2 AND machine_type=$3', [knitCategoryId, COMPANY_ID, machineType]);
    if (!category.rows.length) return res.status(400).json({ success: false, error: 'Choose a knit type from the selected Jacquard group' });
    combinedBytes = decodeUpload(req.body?.combined_file, MAX_DESIGN_BYTES, 'Combined design file');
    previewBytes = decodeUpload(req.body?.preview_file, MAX_PREVIEW_BYTES, 'Preview image');
    previewType = String(req.body.preview_file.content_type || '').toLowerCase();
    if (!PREVIEW_TYPES.has(previewType)) return res.status(400).json({ success: false, error: 'Preview must be a PNG, JPEG, WebP or GIF image' });
  } catch (error) {
    return res.status(400).json({ success: false, error: error.message });
  }

  const id = crypto.randomUUID();
  const directory = path.join(storageRoot, id);
  const combinedName = safeName(req.body.combined_file.name, 'design.bin');
  const previewName = safeName(req.body.preview_file.name, 'preview');
  try {
    await fs.mkdir(directory, { recursive: true });
    const combinedPath = path.join(directory, 'combined');
    const previewPath = path.join(directory, 'preview');
    await fs.writeFile(combinedPath, combinedBytes, { flag: 'wx' });
    await fs.writeFile(previewPath, previewBytes, { flag: 'wx' });
    const result = await pool.query(`
      INSERT INTO master.designs
        (id, company_id, design_no, name, notes, machine_type, knit_category_id,
         combined_file_name, combined_file_path, combined_file_size, preview_file_name, preview_file_path)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
      RETURNING id, design_no, name, notes, machine_type, knit_category_id,
        combined_file_name, combined_file_size, preview_file_name, created_at, updated_at
    `, [id, COMPANY_ID, designNo, name, notes || null, machineType, knitCategoryId,
      combinedName, combinedPath, combinedBytes.length, previewName, previewPath]);
    const row = result.rows[0];
    res.status(201).json({ success: true, design: { ...row, id: String(row.id), knit_category_name: category.rows[0].name, combined_file_size: Number(row.combined_file_size) } });
  } catch (error) {
    await fs.rm(directory, { recursive: true, force: true }).catch(() => {});
    if (error.code === '23505') return res.status(409).json({ success: false, error: `Design number "${designNo}" already exists` });
    console.error('Create design failed:', error);
    res.status(500).json({ success: false, error: 'Failed to save design' });
  }
});

async function sendStoredFile(req, res, kind) {
  try {
    const column = kind === 'preview' ? 'preview_file_path' : 'combined_file_path';
    const nameColumn = kind === 'preview' ? 'preview_file_name' : 'combined_file_name';
    const result = await pool.query(`SELECT ${column} AS file_path, ${nameColumn} AS file_name FROM master.designs WHERE id=$1 AND company_id=$2`, [req.params.id, COMPANY_ID]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Design not found' });
    const row = result.rows[0];
    if (!row.file_path) return res.status(404).json({ success: false, error: 'This design has no preview image' });
    const root = path.resolve(storageRoot) + path.sep;
    const filePath = path.resolve(row.file_path);
    if (!filePath.startsWith(root)) return res.status(500).json({ success: false, error: 'Stored design file is invalid' });
    await fs.access(filePath);
    if (kind === 'preview') {
      const ext = path.extname(row.file_name || '').toLowerCase();
      const contentType = ({ '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp', '.gif': 'image/gif' })[ext] || 'application/octet-stream';
      res.type(contentType);
      return res.sendFile(filePath);
    }
    res.download(filePath, safeName(row.file_name, 'design.bin'));
  } catch (error) {
    if (error.code === 'ENOENT') return res.status(404).json({ success: false, error: 'Stored design file is missing' });
    console.error('Download design file failed:', error);
    res.status(500).json({ success: false, error: 'Failed to retrieve design file' });
  }
}

router.get('/:id/file', (req, res) => sendStoredFile(req, res, 'file'));
router.get('/:id/preview', (req, res) => sendStoredFile(req, res, 'preview'));

module.exports = router;

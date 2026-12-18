const express = require('express');
const { pool } = require('../db');
const { requireAdmin } = require('../middleware/auth');

const router = express.Router();
const clean = value => value == null ? '' : String(value).trim();

router.get('/', async (req, res) => {
  try {
    const result = await pool.query(`
      SELECT t.id,t.title,t.description,t.due_date,t.status,t.created_at,t.completed_at,
        t.created_by,t.assigned_to,creator.display_name AS created_by_name,
        assignee.display_name AS assigned_to_name
      FROM core.user_tasks t
      JOIN core.users creator ON creator.id=t.created_by
      JOIN core.users assignee ON assignee.id=t.assigned_to
      WHERE t.company_id=$1 AND t.assigned_to=$2
      ORDER BY CASE WHEN t.status='pending' THEN 0 ELSE 1 END,
        t.due_date NULLS LAST,t.created_at DESC
    `, [req.user.companyId, req.user.id]);
    res.json({ success: true, tasks: result.rows });
  } catch (error) {
    console.error('Load tasks failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not load tasks.' });
  }
});

router.post('/', async (req, res) => {
  const title = clean(req.body?.title);
  const description = clean(req.body?.description);
  const assignedTo = clean(req.body?.assignedTo) || req.user.id;
  const dueDate = clean(req.body?.dueDate) || null;
  if (!title || title.length > 200) return res.status(400).json({ success: false, error: 'Enter a task title (up to 200 characters).' });
  if (description.length > 2000) return res.status(400).json({ success: false, error: 'Task details must be 2,000 characters or fewer.' });
  if (dueDate && !/^\d{4}-\d{2}-\d{2}$/.test(dueDate)) return res.status(400).json({ success: false, error: 'Choose a valid due date.' });
  const isAdmin = (req.user.roles || []).some(role => role.toLowerCase() === 'administrator');
  if (assignedTo !== req.user.id && !isAdmin) return res.status(403).json({ success: false, error: 'Only an administrator can assign tasks to another user.' });
  try {
    const result = await pool.query(`
      INSERT INTO core.user_tasks(company_id,created_by,assigned_to,title,description,due_date)
      SELECT $1,$2,u.id,$4,$5,$6::date FROM core.users u
      WHERE u.id=$3 AND u.company_id=$1 AND u.is_active=TRUE
      RETURNING id,title,description,due_date,status,created_at,completed_at,created_by,assigned_to
    `, [req.user.companyId, req.user.id, assignedTo, title, description, dueDate]);
    if (!result.rows.length) return res.status(400).json({ success: false, error: 'Choose an active user in this company.' });
    res.status(201).json({ success: true, task: result.rows[0] });
  } catch (error) {
    console.error('Create task failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not create task.' });
  }
});

router.patch('/:id', async (req, res) => {
  const status = clean(req.body?.status);
  if (!['pending','completed'].includes(status)) return res.status(400).json({ success: false, error: 'Choose a valid task status.' });
  const isAdmin = (req.user.roles || []).some(role => role.toLowerCase() === 'administrator');
  try {
    const result = await pool.query(`
      UPDATE core.user_tasks SET status=$1,
        completed_at=CASE WHEN $1='completed' THEN COALESCE(completed_at,NOW()) ELSE NULL END,
        updated_at=NOW()
      WHERE id=$2 AND company_id=$3 AND (assigned_to=$4 OR $5=TRUE)
      RETURNING id,status,completed_at
    `, [status, req.params.id, req.user.companyId, req.user.id, isAdmin]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Task not found.' });
    res.json({ success: true, task: result.rows[0] });
  } catch (error) {
    console.error('Update task failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not update task.' });
  }
});

router.delete('/:id', async (req, res) => {
  const isAdmin = (req.user.roles || []).some(role => role.toLowerCase() === 'administrator');
  try {
    const result = await pool.query(`
      DELETE FROM core.user_tasks WHERE id=$1 AND company_id=$2
        AND (assigned_to=$3 OR $4=TRUE) RETURNING id
    `, [req.params.id, req.user.companyId, req.user.id, isAdmin]);
    if (!result.rows.length) return res.status(404).json({ success: false, error: 'Task not found.' });
    res.json({ success: true });
  } catch (error) {
    console.error('Delete task failed:', error.message);
    res.status(500).json({ success: false, error: 'Could not delete task.' });
  }
});

module.exports = router;

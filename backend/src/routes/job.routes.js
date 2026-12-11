const express = require('express');
const { pool } = require('../db');
const router = express.Router();
const { validateYarnMix, sameYarnMix } = require('../domain/job_validation');

const { COMPANY_ID } = require('../config');
const JOB_STATUSES = new Set(['OPEN','RUNNING','PAUSED','YARN_REQUIRED','COMPLETED','CLOSED','CANCELLED']);

function cleanString(v) { return v == null ? '' : String(v).trim(); }
function validDate(value) {
  const date = cleanString(value);
  if (!date) return true;
  return /^\d{4}-\d{2}-\d{2}$/.test(date) && !Number.isNaN(Date.parse(`${date}T00:00:00Z`)) && new Date(`${date}T00:00:00Z`).toISOString().slice(0,10) === date;
}
function toNumber(v, fallback = 0) {
  if (v == null || v === '') return fallback;
  const n = Number(v);
  return Number.isFinite(n) ? n : fallback;
}
function uuid(v) { return String(v || ''); }
function effectiveJobStatusFromState(status, resumeStatus, hasRequirements, shortage) {
  if (status === 'YARN_REQUIRED' && hasRequirements && !shortage) return resumeStatus || 'OPEN';
  if (shortage && ['OPEN','RUNNING'].includes(status)) return 'YARN_REQUIRED';
  return status;
}
function effectiveJobStatus(status, resumeStatus, requirements, issuedByYarnId) {
  const hasRequirements = requirements.length > 0;
  const shortage = requirements.some(yarn =>
    Number(yarn.required_kg || 0) - (issuedByYarnId.get(String(yarn.yarn_id)) || 0) > 0.01,
  );
  return effectiveJobStatusFromState(status,resumeStatus,hasRequirements,shortage);
}


async function getJobById(client, id) {
  const result = await client.query(`
    SELECT
      j.id, j.job_no, j.job_date, j.due_date, j.party_id,
      COALESCE(p.name,'') AS party_name,
      j.fabric_id, COALESCE(f.name,'') AS fabric_name,
      j.design_no, j.gsm AS job_gsm, j.diameter AS job_diameter,
      j.stitch_length AS job_stitch_length, j.order_quantity_kg,
      j.status, j.status_before_yarn_required, j.notes, j.created_at, j.updated_at,
      COALESCE(prod.produced_quantity,0) AS produced_quantity,
      GREATEST(j.order_quantity_kg-COALESCE(prod.produced_quantity,0),0) AS remaining_quantity,
      COALESCE((
        SELECT ARRAY_AGG(DISTINCT jom2.machine_id)
        FROM jobwork.job_order_machines jom2
        WHERE jom2.job_order_id=j.id
          AND jom2.machine_id IS NOT NULL
      ), ARRAY[]::uuid[]) AS machine_ids,
      COALESCE((
        SELECT ARRAY_AGG(DISTINCT m2.machine_no::text)
        FROM jobwork.job_order_machines jom3
        JOIN master.machines m2 ON m2.id=jom3.machine_id
        WHERE jom3.job_order_id=j.id
          AND m2.machine_no IS NOT NULL
      ), ARRAY[]::text[]) AS machine_numbers
    FROM jobwork.job_orders j
    LEFT JOIN master.parties p ON p.id=j.party_id
    LEFT JOIN master.fabrics f ON f.id=j.fabric_id
    LEFT JOIN (
      SELECT job_order_id, COALESCE(SUM(r.net_weight_kg),0) produced_quantity
      FROM production.fabric_production fp
      JOIN production.fabric_production_rolls r ON r.production_id=fp.id
      WHERE fp.status='POSTED'
      GROUP BY job_order_id
    ) prod ON prod.job_order_id=j.id
    WHERE (j.id::text=$1 OR j.job_no=$1) AND j.company_id=$2
  `, [id, COMPANY_ID]);
  if (!result.rows.length) return null;
  const j = result.rows[0];
  const jobId = j.id;

  // Read job yarn links separately from yarn master data.
  // Keeping these as two simple queries avoids the PostgreSQL GROUP BY error
  // that was being raised while loading job details.
  const yarnLinks = await client.query(`
    SELECT id, job_order_id, yarn_id, requirement_percent, required_kg
    FROM jobwork.job_order_yarns
    WHERE job_order_id=$1
    ORDER BY created_at, id
  `, [jobId]);

  const issuedYarn = await client.query(`
    SELECT yarn_id, GREATEST(SUM(quantity_kg-returned_kg),0) AS issued_kg
    FROM (
      SELECT yil.yarn_id, yil.quantity_kg,
        COALESCE((SELECT SUM(rl.quantity_kg)
          FROM jobwork.yarn_return_lines rl
          JOIN jobwork.yarn_returns rr ON rr.id=rl.return_id
          WHERE rl.issue_line_id=yil.id AND rr.status='POSTED'),0) AS returned_kg
      FROM jobwork.yarn_issues yi
      JOIN jobwork.yarn_issue_lines yil ON yil.issue_id=yi.id
      WHERE yi.job_order_id=$1 AND yi.status='POSTED'
    ) issued_lines
    GROUP BY yarn_id
  `, [jobId]);
  const issuedByYarnId = new Map(issuedYarn.rows.map(y => [String(y.yarn_id), Number(y.issued_kg || 0)]));

  const yarnIds = [...new Set(yarnLinks.rows.map(y => String(y.yarn_id)).filter(Boolean))];
  let yarnMaster = [];
  if (yarnIds.length) {
    const yarnResult = await client.query(`
      SELECT id, name
      FROM master.yarns
      WHERE id = ANY($1::uuid[])
    `, [yarnIds]);
    yarnMaster = yarnResult.rows;
  }
  const yarnById = new Map(yarnMaster.map(y => [String(y.id), y]));
  const yarns = yarnLinks.rows.map(y => {
    const masterYarn = yarnById.get(String(y.yarn_id));
    return {
      id: y.id,
      job_order_id: y.job_order_id,
      yarn_id: y.yarn_id,
      yarn_name: masterYarn?.name || '',
      yarn_count: '',
      requirement_percent: y.requirement_percent,
      required_kg: y.required_kg
    };
  });

  const production = await client.query(`
    SELECT
      fp.id, fp.job_order_id, fp.machine_id, fp.production_date,
      r.roll_no, r.net_weight_kg AS quantity_kg, r.meters, r.width_inches,
      r.gsm, r.remarks, fp.status, fp.created_at, COALESCE(m.machine_no,'') AS machine_no
    FROM production.fabric_production fp
    LEFT JOIN production.fabric_production_rolls r ON r.production_id=fp.id
    LEFT JOIN master.machines m ON m.id=fp.machine_id AND m.company_id=fp.company_id
    WHERE fp.job_order_id=$1
    ORDER BY fp.production_date DESC, fp.id DESC, r.roll_no
  `, [jobId]);

  const machineIds = (j.machine_ids || []).map(String);
  const machineNumbers = (j.machine_numbers || []).map(String);
  const status = effectiveJobStatus(j.status, j.status_before_yarn_required, yarnLinks.rows, issuedByYarnId);
  return {
    id: String(j.id), jobNo:j.job_no, jobDate:j.job_date, createdAt:j.created_at,
    partyId: j.party_id ? String(j.party_id) : null, partyName:j.party_name,
    fabricId:j.fabric_id ? String(j.fabric_id) : null, fabricName:j.fabric_name,
    designNo:j.design_no || '', gsm: j.job_gsm == null ? 0 : Number(j.job_gsm),
    diameter:j.job_diameter == null ? null : Number(j.job_diameter),
    stitchLength:j.job_stitch_length == null ? null : Number(j.job_stitch_length),
    orderQuantity:Number(j.order_quantity_kg || 0), producedQuantity:Number(j.produced_quantity || 0),
    remainingQuantity:Number(j.remaining_quantity || 0), status, notes:j.notes || '', dueDate:j.due_date,
    machineIds, machineNumbers: machineNumbers.join(', '), machines: machineNumbers,
    yarns:yarns.map(y=>({
      id:String(y.id), yarnId:String(y.yarn_id), jobOrderId:String(y.job_order_id),
      yarnName:y.yarn_name, yarnCount:y.yarn_count, requirementPercent:y.requirement_percent == null ? null : Number(y.requirement_percent),
      requiredKg:Number(y.required_kg || 0), issuedKg:issuedByYarnId.get(String(y.yarn_id)) || 0, returnedKg:0, wasteKg:0
    })),
    production:production.rows.map(r=>({
      id:String(r.id), jobOrderId:String(r.job_order_id), machineId:r.machine_id ? String(r.machine_id):null,
      productionDate:r.production_date, rollNo:r.roll_no || '', quantityKg:Number(r.quantity_kg || 0),
      meters:r.meters == null ? 0:Number(r.meters), widthInches:r.width_inches == null ? null:Number(r.width_inches),
      gsm:r.gsm == null ? null:Number(r.gsm), remarks:r.remarks || '', status:r.status,
      machineNo:r.machine_no || '', createdAt:r.created_at
    }))
  };
}

router.get('/', async (req,res)=>{
  try {
    const values=[COMPANY_ID], conditions=['j.company_id=$1'];
    const search=cleanString(req.query.search), status=cleanString(req.query.status);
    if(search){values.push(`%${search}%`); conditions.push(`(j.job_no ILIKE $${values.length} OR COALESCE(p.name,'') ILIKE $${values.length} OR COALESCE(f.name,'') ILIKE $${values.length})`);}
    if(status){values.push(status.toUpperCase()); conditions.push(`j.status=$${values.length}`);}
    const result=await pool.query(`
      SELECT
        j.id,j.job_no,j.job_date,j.created_at,j.due_date,j.party_id,COALESCE(p.name,'') party_name,
        j.fabric_id,COALESCE(f.name,'') fabric_name,j.gsm,j.diameter,j.stitch_length,j.order_quantity_kg,j.status,j.design_no,
        j.status_before_yarn_required,j.notes,
        EXISTS(SELECT 1 FROM jobwork.job_order_yarns jy WHERE jy.job_order_id=j.id) AS has_yarn_requirements,
        EXISTS(
          SELECT 1 FROM jobwork.job_order_yarns jy
          WHERE jy.job_order_id=j.id AND jy.required_kg > COALESCE((
            SELECT SUM(yil.quantity_kg - COALESCE((
              SELECT SUM(rl.quantity_kg) FROM jobwork.yarn_return_lines rl
              JOIN jobwork.yarn_returns rr ON rr.id=rl.return_id
              WHERE rl.issue_line_id=yil.id AND rr.status='POSTED'
            ),0))
            FROM jobwork.yarn_issues yi
            JOIN jobwork.yarn_issue_lines yil ON yil.issue_id=yi.id
            WHERE yi.job_order_id=j.id AND yi.status='POSTED' AND yil.yarn_id=jy.yarn_id
          ),0)+0.01
        ) AS yarn_shortage,
        COALESCE(prod.produced_quantity,0) produced_quantity,
        GREATEST(j.order_quantity_kg-COALESCE(prod.produced_quantity,0),0) remaining_quantity,
        COALESCE((
          SELECT ARRAY_AGG(DISTINCT jom2.machine_id)
          FROM jobwork.job_order_machines jom2
          WHERE jom2.job_order_id=j.id
            AND jom2.machine_id IS NOT NULL
        ),ARRAY[]::uuid[]) machine_ids,
        COALESCE((
          SELECT ARRAY_AGG(DISTINCT m2.machine_no::text)
          FROM jobwork.job_order_machines jom3
          JOIN master.machines m2 ON m2.id=jom3.machine_id
          WHERE jom3.job_order_id=j.id
            AND m2.machine_no IS NOT NULL
        ),ARRAY[]::text[]) machine_numbers
      FROM jobwork.job_orders j
      LEFT JOIN master.parties p ON p.id=j.party_id
      LEFT JOIN master.fabrics f ON f.id=j.fabric_id
      LEFT JOIN (
        SELECT fp.job_order_id,COALESCE(SUM(r.net_weight_kg),0) produced_quantity
        FROM production.fabric_production fp
        JOIN production.fabric_production_rolls r ON r.production_id=fp.id
        WHERE fp.status='POSTED'
        GROUP BY fp.job_order_id
      ) prod ON prod.job_order_id=j.id
      WHERE ${conditions.join(' AND ')}
      ORDER BY j.job_date DESC,j.created_at DESC
    `,values);
    res.json({success:true,jobs:result.rows.map(j=>({...j,id:String(j.id),partyId:j.party_id?String(j.party_id):null,
      fabricId:j.fabric_id?String(j.fabric_id):null,gsm:j.gsm==null?0:Number(j.gsm),
      diameter:j.diameter==null?null:Number(j.diameter),stitchLength:j.stitch_length==null?null:Number(j.stitch_length),
      orderQuantity:Number(j.order_quantity_kg||0),producedQuantity:Number(j.produced_quantity||0),
      status:effectiveJobStatusFromState(j.status,j.status_before_yarn_required,j.has_yarn_requirements,j.yarn_shortage),
      remainingQuantity:Number(j.remaining_quantity||0),machineIds:(j.machine_ids||[]).map(String),
      machineNumbers:(j.machine_numbers||[]).map(String).join(', ')}))});
  }catch(e){console.error('Get jobs failed:',e);res.status(500).json({success:false,error:e.message||'Failed to load job orders'});}
});

router.get('/:jobNo/yarn-history', async (req,res)=>{
  try{
    const result=await pool.query(`
      SELECT l.id,l.movement_date,l.created_at,l.quantity_out::float quantity,l.movement_type,l.reference_type,
             l.reference_id,l.remarks,l.location_id,COALESCE(loc.name,'') location_name,
             l.yarn_lot_id,yl.lot_no,y.id yarn_id,y.name yarn_name,y.count yarn_count,COALESCE(c.name,'') color_name
      FROM inventory.yarn_ledger l
      JOIN jobwork.job_orders jo ON jo.job_no=$1 AND l.reference_type='YARN_ISSUE' AND l.reference_id=(
        SELECT yi.id FROM jobwork.yarn_issues yi WHERE yi.job_order_id=jo.id LIMIT 1)
      JOIN master.yarn_lots yl ON yl.id=l.yarn_lot_id
      JOIN master.yarns y ON y.id=yl.yarn_id
      LEFT JOIN master.colors c ON c.id=yl.color_id
      LEFT JOIN master.locations loc ON loc.id=l.location_id
      WHERE l.quantity_out>0 ORDER BY l.movement_date DESC,l.id DESC
    `,[req.params.jobNo]);
    res.json({success:true,history:result.rows});
  }catch(e){console.error('Get yarn history failed:',e);res.status(500).json({success:false,error:e.message});}
});

router.get('/:jobNo/production-history', async(req,res)=>{
  try{
    const result=await pool.query(`
      SELECT fp.id,fp.job_order_id,fp.machine_id,fp.production_date,r.roll_no,r.net_weight_kg quantity_kg,r.remarks,r.created_at
      FROM production.fabric_production fp
      LEFT JOIN production.fabric_production_rolls r ON r.production_id=fp.id
      JOIN jobwork.job_orders jo ON jo.id=fp.job_order_id
      WHERE jo.job_no=$1 ORDER BY fp.production_date DESC,fp.id DESC
    `,[req.params.jobNo]);
    res.json({success:true,history:result.rows});
  }catch(e){console.error('Get production history failed:',e);res.status(500).json({success:false,error:e.message});}
});

router.get('/:id',async(req,res)=>{
  try{const job=await getJobById(pool,req.params.id);if(!job)return res.status(404).json({success:false,error:'Job order not found'});res.json({success:true,job});}
  catch(e){console.error('Get job failed:',e);res.status(500).json({success:false,error:e.message});}
});

router.post('/',async(req,res)=>{
  const b=req.body||{};
  const partyId=uuid(b.party_id??b.partyId), fabricId=uuid(b.fabric_id??b.fabricId);
  const qty=toNumber(b.order_quantity??b.orderQuantity);
  const gsm=toNumber(b.gsm);
  const diameterValue=b.diameter??b.dia;
  const stitchValue=b.stitch_length??b.stitchLength??b.sl;
  const diameter=diameterValue==null||diameterValue===''?null:Number(diameterValue);
  const stitchLength=stitchValue==null||stitchValue===''?null:Number(stitchValue);
  const status=cleanString(b.status).toUpperCase()||'OPEN';
  const dueDate=b.due_date??b.dueDate??null;
  if(!partyId||!fabricId||qty<=0||gsm<=0)return res.status(400).json({success:false,error:'Party, fabric, GSM and order quantity are required'});
  if(!JOB_STATUSES.has(status))return res.status(400).json({success:false,error:'Choose a valid job status'});
  if(!validDate(dueDate))return res.status(400).json({success:false,error:'Target delivery date must be a valid date'});
  if((diameter!==null&&(!Number.isFinite(diameter)||diameter<=0))||(stitchLength!==null&&(!Number.isFinite(stitchLength)||stitchLength<=0)))return res.status(400).json({success:false,error:'Dia and stitch length must be positive numbers when entered.'});
  const machines=Array.isArray(b.machines??b.machine_ids??b.machineIds)?(b.machines??b.machine_ids??b.machineIds):[];
  const yarns=b.yarns===undefined?[]:b.yarns;
  const yarnError=validateYarnMix(yarns);
  if(yarnError)return res.status(400).json({success:false,error:yarnError});
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const fy=await client.query(`SELECT id FROM core.financial_years WHERE company_id=$1 AND is_current AND NOT is_closed LIMIT 1`,[COMPANY_ID]);
    if(!fy.rows.length)throw new Error('No open financial year for company');
    const party=await client.query(`SELECT id FROM master.parties WHERE id=$1 AND company_id=$2 AND is_active`,[partyId,COMPANY_ID]);
    if(!party.rows.length)throw new Error('Selected party does not exist');
    const fabric=await client.query(`SELECT id FROM master.fabrics WHERE id=$1 AND company_id=$2 AND is_active`,[fabricId,COMPANY_ID]);
    if(!fabric.rows.length)throw new Error('Selected fabric does not exist');
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))',['JOB_ORDER:'+COMPANY_ID]);
    const number=await client.query(`SELECT COALESCE(MAX(CAST(NULLIF(SUBSTRING(job_no FROM '^BBJO-([0-9]+)$'),'') AS INTEGER)),0)+1 next_no FROM jobwork.job_orders WHERE company_id=$1`,[COMPANY_ID]);
    const jobNo=`BBJO-${String(Number(number.rows[0].next_no)).padStart(5,'0')}`;
    const inserted=await client.query(`
      INSERT INTO jobwork.job_orders(company_id,financial_year_id,job_no,job_date,due_date,party_id,fabric_id,design_no,gsm,diameter,stitch_length,order_quantity_kg,status,status_before_yarn_required,notes)
      VALUES($1,$2,$3,COALESCE($4::date,CURRENT_DATE),NULLIF($5,'')::date,$6,$7,$8,$9,$10,$11,$12,$13,CASE WHEN $13::varchar='YARN_REQUIRED' THEN 'OPEN' ELSE NULL END,NULLIF($14,'')) RETURNING id
    `,[COMPANY_ID,fy.rows[0].id,jobNo,b.job_date??b.jobDate??null,cleanString(dueDate),partyId,fabricId,cleanString(b.design_no??b.designNo)||null,gsm,diameter,stitchLength,qty,status,cleanString(b.notes)]);
    const jobId=inserted.rows[0].id;
    for(const m of machines){
      const mid=typeof m==='object'?(m.machine_id??m.id):m;
      if(!mid)continue;
    const check=await client.query(`
  SELECT id
  FROM master.machines
  WHERE company_id=$1
    AND is_active
    AND (id::text=$2 OR machine_no=$2)
  LIMIT 1
`,[COMPANY_ID,String(mid)]);

if(!check.rows.length)throw new Error(`Machine ${mid} does not exist`);

await client.query(
  `INSERT INTO jobwork.job_order_machines(job_order_id,machine_id,is_primary)
   VALUES($1,$2,$3) ON CONFLICT DO NOTHING`,
  [jobId,check.rows[0].id,0]
);  
      
    }
    for(const y of yarns){
      const yarnId=uuid(y.yarn_id??y.yarnId);
      const required=toNumber(y.required_kg??y.requiredKg);
      if(!yarnId||required<=0)throw new Error('Each yarn requirement needs a yarn and required kg');
      const check=await client.query(`SELECT id FROM master.yarns WHERE id=$1 AND is_active`,[yarnId]);
      if(!check.rows.length)throw new Error(`Yarn ${yarnId} does not exist`);
      const percent=y.requirement_percent??y.requirementPercent;
      await client.query(`INSERT INTO jobwork.job_order_yarns(job_order_id,yarn_id,requirement_percent,required_kg) VALUES($1,$2,$3,$4)`,[jobId,yarnId,percent===''||percent==null?null:Number(percent),required]);
    }
    const savedJob=await getJobById(client,jobId);
    await client.query('COMMIT');
    res.status(201).json({success:true,job:savedJob});
  }catch(e){await client.query('ROLLBACK');console.error('Create job failed:',e);res.status(500).json({success:false,error:e.message});}
  finally{client.release();}
});

router.put('/:id',async(req,res)=>{
  const b=req.body||{};
  const has=key=>Object.prototype.hasOwnProperty.call(b,key);
  const status=has('status')?cleanString(b.status).toUpperCase():null;
  const dueDate=b.due_date??b.dueDate;
  if(status&&!JOB_STATUSES.has(status))return res.status(400).json({success:false,error:'Choose a valid job status'});
  if(has('due_date')||has('dueDate'))if(!validDate(dueDate))return res.status(400).json({success:false,error:'Target delivery date must be a valid date'});
  if(b.yarns!==undefined){
    const yarnError=validateYarnMix(b.yarns);
    if(yarnError)return res.status(400).json({success:false,error:yarnError});
  }
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const id=req.params.id;
    const exists=await client.query(`SELECT id,order_quantity_kg,status,status_before_yarn_required FROM jobwork.job_orders WHERE id=$1 AND company_id=$2 FOR UPDATE`,[id,COMPANY_ID]);
    if(!exists.rows.length){await client.query('ROLLBACK');return res.status(404).json({success:false,error:'Job order not found'});}
    let updateYarns=b.yarns!==undefined;
    const requestedOrder=b.order_quantity??b.orderQuantity;
    if(updateYarns||requestedOrder!=null){
      const activity=await client.query(`
        SELECT EXISTS(SELECT 1 FROM jobwork.yarn_issues WHERE job_order_id=$1 AND status='POSTED')
          OR EXISTS(SELECT 1 FROM jobwork.setting_cloth_entries WHERE job_order_id=$1) AS locked
      `,[id]);
      if(activity.rows[0].locked){
        const orderChanged=requestedOrder!=null&&Math.abs(Number(requestedOrder)-Number(exists.rows[0].order_quantity_kg))>0.001;
        let mixChanged=false;
        if(updateYarns){
          const currentYarns=await client.query(`SELECT yarn_id,requirement_percent,required_kg FROM jobwork.job_order_yarns WHERE job_order_id=$1`,[id]);
          mixChanged=!sameYarnMix(currentYarns.rows,b.yarns,exists.rows[0].order_quantity_kg);
        }
        if(orderChanged||mixChanged){
          await client.query('ROLLBACK');
          return res.status(409).json({success:false,error:'Yarn requirements and order quantity cannot be changed after yarn has been issued or setting cloth recorded.'});
        }
        updateYarns=false;
      }
    }

    const diameterValue=b.diameter??b.dia;
    const stitchValue=b.stitch_length??b.stitchLength??b.sl;
    const diameter=diameterValue==null||diameterValue===''?null:Number(diameterValue);
    const stitchLength=stitchValue==null||stitchValue===''?null:Number(stitchValue);
    if((diameter!==null&&(!Number.isFinite(diameter)||diameter<=0))||(stitchLength!==null&&(!Number.isFinite(stitchLength)||stitchLength<=0)))throw new Error('Dia and stitch length must be positive numbers when entered.');
    await client.query(`
      UPDATE jobwork.job_orders SET job_date=COALESCE($1::date,job_date),party_id=COALESCE($2,party_id),
      fabric_id=COALESCE($3,fabric_id),design_no=COALESCE(NULLIF($4,''),design_no),
      gsm=COALESCE($5,gsm),diameter=COALESCE($6,diameter),stitch_length=COALESCE($7,stitch_length),
      order_quantity_kg=COALESCE($8,order_quantity_kg),status=COALESCE(NULLIF($9,''),status),
      notes=CASE WHEN $10 THEN NULLIF($11,'') ELSE notes END,
      due_date=CASE WHEN $12 THEN NULLIF($13,'')::date ELSE due_date END,
      status_before_yarn_required=CASE WHEN $16 THEN CASE WHEN $9='YARN_REQUIRED' THEN COALESCE(status_before_yarn_required,status) ELSE NULL END ELSE status_before_yarn_required END,
      updated_at=NOW() WHERE id=$14 AND company_id=$15
    `,[b.job_date??b.jobDate??null,b.party_id??b.partyId??null,b.fabric_id??b.fabricId??null,
      cleanString(b.design_no??b.designNo),toNumber(b.gsm)||null,diameter,stitchLength,toNumber(b.order_quantity??b.orderQuantity)||null,
      status,has('notes'),cleanString(b.notes),has('due_date')||has('dueDate'),cleanString(dueDate),id,COMPANY_ID,has('status')]);
    if(b.machines!==undefined||b.machine_ids!==undefined||b.machineIds!==undefined){
      const list=b.machines??b.machine_ids??b.machineIds??[];
      await client.query(`DELETE FROM jobwork.job_order_machines WHERE job_order_id=$1`,[id]);
      for(const m of list){
        const mid=typeof m==='object'?(m.machine_id??m.id):m;
        if(!mid)continue;
        const check=await client.query(`SELECT id FROM master.machines WHERE company_id=$1 AND is_active AND (id::text=$2 OR machine_no=$2) LIMIT 1`,[COMPANY_ID,String(mid)]);
        if(!check.rows.length)throw new Error(`Machine ${mid} does not exist`);
        await client.query(`INSERT INTO jobwork.job_order_machines(job_order_id,machine_id,is_primary) VALUES($1,$2,false) ON CONFLICT DO NOTHING`,[id,check.rows[0].id]);
      }
    }
    if(updateYarns){
      await client.query(`DELETE FROM jobwork.job_order_yarns WHERE job_order_id=$1`,[id]);
      for(const y of b.yarns){const yarnId=uuid(y.yarn_id??y.yarnId);const required=toNumber(y.required_kg??y.requiredKg);if(yarnId&&required>0)await client.query(`INSERT INTO jobwork.job_order_yarns(job_order_id,yarn_id,requirement_percent,required_kg) VALUES($1,$2,$3,$4)`,[id,yarnId,y.requirement_percent??y.requirementPercent??null,required]);}
    }
    const savedJob=await getJobById(client,id);
    await client.query('COMMIT');
    res.json({success:true,job:savedJob});
  }catch(e){await client.query('ROLLBACK');console.error('Update job failed:',e);res.status(500).json({success:false,error:e.message});}
  finally{client.release();}
});

router.patch('/:id/status',async(req,res)=>{
  const status=cleanString(req.body?.status).toUpperCase();
  if(!JOB_STATUSES.has(status))return res.status(400).json({success:false,error:'Choose a valid job status'});
  try{
    const updated=await pool.query(`
      UPDATE jobwork.job_orders SET
        status_before_yarn_required=CASE WHEN $1='YARN_REQUIRED' THEN COALESCE(NULLIF(status,'YARN_REQUIRED'),status_before_yarn_required,'OPEN') ELSE NULL END,
        status=$1,updated_at=NOW()
      WHERE id=$2 AND company_id=$3 RETURNING id
    `,[status,req.params.id,COMPANY_ID]);
    if(!updated.rows.length)return res.status(404).json({success:false,error:'Job order not found'});
    const job=await getJobById(pool,req.params.id);
    return res.json({success:true,job});
  }catch(e){console.error('Update job status failed:',e);return res.status(500).json({success:false,error:e.message||'Failed to update job status'});}
});

router.put('/close/:jobNo',async(req,res)=>{
  try{
    const result=await pool.query(`
      UPDATE jobwork.job_orders SET status='CLOSED',status_before_yarn_required=NULL,updated_at=NOW()
      WHERE job_no=$1 AND company_id=$2 RETURNING id
    `,[req.params.jobNo,COMPANY_ID]);
    if(!result.rows.length)return res.status(404).json({success:false,error:'Job order not found'});
    return res.json({success:true,message:`${req.params.jobNo} closed successfully`});
  }catch(e){console.error('Close job failed:',e);return res.status(500).json({success:false,error:e.message||'Failed to close job'});}
});

router.delete('/:id',async(req,res)=>{
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const id=req.params.id;
    const j=await client.query(`SELECT id,job_no FROM jobwork.job_orders WHERE id=$1 AND company_id=$2 FOR UPDATE`,[id,COMPANY_ID]);
    if(!j.rows.length){await client.query('ROLLBACK');return res.status(404).json({success:false,error:'Job order not found'});}
    const posted=await client.query(`SELECT 1 FROM jobwork.yarn_issues WHERE job_order_id=$1 AND status='POSTED' LIMIT 1`,[id]);
    const prod=await client.query(`SELECT 1 FROM production.fabric_production WHERE job_order_id=$1 AND status='POSTED' LIMIT 1`,[id]);
    const settingCloth=await client.query(`SELECT 1 FROM jobwork.setting_cloth_entries WHERE job_order_id=$1 LIMIT 1`,[id]);
    if(posted.rows.length||prod.rows.length||settingCloth.rows.length){await client.query('ROLLBACK');return res.status(409).json({success:false,error:`${j.rows[0].job_no} cannot be deleted after yarn or production activity.`});}
    await client.query(`DELETE FROM jobwork.job_order_machines WHERE job_order_id=$1`,[id]);
    await client.query(`DELETE FROM jobwork.job_order_yarns WHERE job_order_id=$1`,[id]);
    await client.query(`DELETE FROM jobwork.job_orders WHERE id=$1`,[id]);
    await client.query('COMMIT');res.json({success:true,message:`${j.rows[0].job_no} deleted successfully`,id});
  }catch(e){await client.query('ROLLBACK');console.error('Delete job failed:',e);res.status(500).json({success:false,error:e.message});}
  finally{client.release();}
});

router.post('/:id/production',async(req,res)=>{
  const b=req.body||{};
  const jobId=req.params.id;
  const machineId=b.machine_id??b.machineId;
  const qty=toNumber(b.quantity_kg??b.quantityKg);
  if(!machineId||qty<=0)return res.status(400).json({success:false,error:'Machine and positive quantity_kg are required'});
  const client=await pool.connect();
  let inTransaction=false;
  try{
    await client.query('BEGIN');
    inTransaction=true;
    const job=await client.query(`SELECT id FROM jobwork.job_orders WHERE id=$1 AND company_id=$2 FOR UPDATE`,[jobId,COMPANY_ID]);
    if(!job.rows.length){await client.query('ROLLBACK');inTransaction=false;return res.status(404).json({success:false,error:'Job order not found'});}
    const machine=await client.query(`SELECT id FROM master.machines WHERE id=$1 AND company_id=$2 AND is_active=true`,[machineId,COMPANY_ID]);
    if(!machine.rows.length){await client.query('ROLLBACK');inTransaction=false;return res.status(400).json({success:false,error:'Machine not found or inactive'});}
    const assigned=await client.query(`SELECT 1 FROM jobwork.job_order_machines WHERE job_order_id=$1 AND machine_id=$2 LIMIT 1`,[jobId,machineId]);
    if(!assigned.rows.length){await client.query('ROLLBACK');inTransaction=false;return res.status(400).json({success:false,error:'Machine is not assigned to this job order'});}
    const prod=await client.query(`
      INSERT INTO production.fabric_production(company_id,financial_year_id,job_order_id,machine_id,production_date,status,notes)
      SELECT $1,fy.id,$2,$3,COALESCE($4::date,CURRENT_DATE),'DRAFT',$5
      FROM core.financial_years fy WHERE fy.company_id=$1 AND fy.is_current AND NOT fy.is_closed
      RETURNING id
    `,[COMPANY_ID,jobId,machineId,b.production_date??b.productionDate??null,cleanString(b.remarks)]);
    if(!prod.rows.length)throw new Error('No open financial year');
    const roll=await client.query(`
      INSERT INTO production.fabric_production_rolls(production_id,roll_no,gross_weight_kg,tare_weight_kg,net_weight_kg,meters,width_inches,gsm,remarks)
      VALUES($1,$2,$3,0,$3,$4,$5,$6,$7)
      RETURNING id,roll_no,net_weight_kg
    `,[prod.rows[0].id,cleanString(b.roll_no??b.rollNo)||null,qty,toNumber(b.meters),b.width_inches??b.widthInches??null,b.gsm??null,cleanString(b.remarks)||null]);
    const posted=await client.query("UPDATE production.fabric_production SET status='POSTED' WHERE id=$1 RETURNING id",[prod.rows[0].id]);
    if(!posted.rows.length)throw new Error('Production entry could not be posted');
    await client.query('COMMIT');
    inTransaction=false;
    res.status(201).json({success:true,production:roll.rows[0]});
  }catch(e){
    if(inTransaction)await client.query('ROLLBACK').catch(()=>{});
    console.error('Add production failed:',e);
    res.status(500).json({success:false,error:e.message});
  }finally{client.release();}
});
router.post('/production-batch',async(req,res)=>{
  const entries=Array.isArray(req.body?.entries)?req.body.entries:[];
  if(!entries.length)return res.status(400).json({success:false,error:'At least one production roll is required'});
  const client=await pool.connect();
  try{
    await client.query('BEGIN');const saved=[];
    for(const b of entries){
      const jobId=b.job_id??b.jobId,machineId=b.machine_id??b.machineId,qty=toNumber(b.quantity_kg??b.quantityKg);
      if(!jobId||!machineId||qty<=0)throw new Error('Each production line needs job, machine and quantity');
      const job=await client.query(`SELECT id FROM jobwork.job_orders WHERE id=$1 AND company_id=$2 FOR UPDATE`,[jobId,COMPANY_ID]);
      if(!job.rows.length)throw new Error('Job order not found');
      const machine=await client.query(`SELECT id FROM master.machines WHERE id=$1 AND company_id=$2 AND is_active=true`,[machineId,COMPANY_ID]);
      if(!machine.rows.length)throw new Error('Machine not found or inactive');
      const assigned=await client.query(`SELECT 1 FROM jobwork.job_order_machines WHERE job_order_id=$1 AND machine_id=$2 LIMIT 1`,[jobId,machineId]);
      if(!assigned.rows.length)throw new Error('Machine is not assigned to this job order');
      const prod=await client.query(`
        INSERT INTO production.fabric_production(company_id,financial_year_id,job_order_id,machine_id,production_date,status,notes)
        SELECT $1,fy.id,$2,$3,COALESCE($4::date,CURRENT_DATE),'DRAFT',$5
        FROM core.financial_years fy WHERE fy.company_id=$1 AND fy.is_current AND NOT fy.is_closed
        RETURNING id
      `,[COMPANY_ID,jobId,machineId,b.production_date??b.productionDate??null,cleanString(b.remarks)]);
      if(!prod.rows.length)throw new Error('No open financial year');
      const roll=await client.query(`
        INSERT INTO production.fabric_production_rolls(production_id,roll_no,gross_weight_kg,tare_weight_kg,net_weight_kg,meters,width_inches,gsm,remarks)
        VALUES($1,$2,$3,0,$3,$4,$5,$6,$7)
        RETURNING id,roll_no,net_weight_kg
      `,[prod.rows[0].id,cleanString(b.roll_no??b.rollNo)||null,qty,toNumber(b.meters),b.width_inches??b.widthInches??null,b.gsm??null,cleanString(b.remarks)||null]);
      const posted=await client.query("UPDATE production.fabric_production SET status='POSTED' WHERE id=$1 RETURNING id",[prod.rows[0].id]);
      if(!posted.rows.length)throw new Error('Production entry could not be posted');
      saved.push(roll.rows[0]);
    }
    await client.query('COMMIT');res.status(201).json({success:true,count:saved.length,production:saved});
  }catch(e){await client.query('ROLLBACK');console.error('Production batch failed:',e);res.status(500).json({success:false,error:e.message});}
  finally{client.release();}
});

module.exports=router;

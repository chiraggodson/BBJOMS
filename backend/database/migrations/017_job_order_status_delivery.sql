ALTER TABLE jobwork.job_orders
  ADD COLUMN IF NOT EXISTS due_date DATE,
  ADD COLUMN IF NOT EXISTS status_before_yarn_required TEXT;

ALTER TABLE jobwork.job_orders
  DROP CONSTRAINT IF EXISTS job_orders_status_check;

ALTER TABLE jobwork.job_orders
  ADD CONSTRAINT job_orders_status_check
  CHECK (status IN (
    'OPEN', 'RUNNING', 'PAUSED', 'YARN_REQUIRED',
    'COMPLETED', 'CLOSED', 'CANCELLED'
  ));

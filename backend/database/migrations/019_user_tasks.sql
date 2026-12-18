BEGIN;
CREATE TABLE IF NOT EXISTS core.user_tasks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES core.users(id) ON DELETE RESTRICT,
  assigned_to UUID NOT NULL REFERENCES core.users(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(title) BETWEEN 1 AND 200),
  description TEXT NOT NULL DEFAULT '',
  due_date DATE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','completed')),
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS user_tasks_assigned_status_idx
  ON core.user_tasks(company_id, assigned_to, status, due_date);
COMMIT;

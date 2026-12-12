BEGIN;

CREATE TABLE IF NOT EXISTS core.user_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES core.users(id) ON DELETE CASCADE,
  token_hash CHAR(64) NOT NULL UNIQUE,
  financial_year_id UUID REFERENCES core.financial_years(id) ON DELETE SET NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS user_sessions_user_expiry_idx
  ON core.user_sessions(user_id, expires_at);

INSERT INTO core.roles(company_id,name,description,is_system)
SELECT c.id,role.name,role.description,TRUE
FROM core.companies c
CROSS JOIN (VALUES
  ('Administrator','Full access to all BBJOMS modules and user administration.'),
  ('Manager','Operational access to all factory modules.'),
  ('Production','View factory data and record production and sampling.'),
  ('Inventory','View factory data and manage yarn inventory and job material.'),
  ('Dispatch','View factory data and prepare fabric dispatches.'),
  ('Viewer','Read-only access to factory modules.')) AS role(name,description)
WHERE c.is_active
ON CONFLICT (company_id,name) DO UPDATE SET description=EXCLUDED.description,is_system=TRUE;

INSERT INTO core.role_permissions(role_id,permission_id)
SELECT r.id,p.id
FROM core.roles r
JOIN core.permissions p ON (
  r.name IN ('Administrator','Manager')
  OR (r.name='Production' AND p.code IN ('dashboard.view','master.view','inventory.view','jobwork.view','production.view','production.create'))
  OR (r.name='Inventory' AND p.code IN ('dashboard.view','master.view','inventory.view','inventory.create','inventory.adjust','jobwork.view'))
  OR (r.name='Dispatch' AND p.code IN ('dashboard.view','master.view','dispatch.view','dispatch.create','reports.view'))
  OR (r.name='Viewer' AND p.code LIKE '%.view')
)
WHERE r.company_id IS NOT NULL
ON CONFLICT DO NOTHING;

COMMIT;

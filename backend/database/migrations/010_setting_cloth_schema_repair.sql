BEGIN;

-- Keep the setting-cloth workflow available on databases that received yarn
-- return migration 006 before its setting-cloth section was installed.
CREATE TABLE IF NOT EXISTS jobwork.setting_cloth_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  job_order_id UUID NOT NULL REFERENCES jobwork.job_orders(id) ON DELETE RESTRICT,
  quantity_kg NUMERIC(14,3) NOT NULL CHECK (quantity_kg > 0),
  entry_date DATE NOT NULL DEFAULT CURRENT_DATE,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS jobwork.setting_cloth_yarn_lines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  setting_cloth_id UUID NOT NULL REFERENCES jobwork.setting_cloth_entries(id) ON DELETE CASCADE,
  yarn_id UUID NOT NULL REFERENCES master.yarns(id) ON DELETE RESTRICT,
  quantity_kg NUMERIC(14,3) NOT NULL CHECK (quantity_kg >= 0),
  requirement_percent NUMERIC(8,4),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (setting_cloth_id, yarn_id)
);

COMMENT ON TABLE jobwork.setting_cloth_entries IS
  'Returned setup fabric recorded separately from chargeable production.';
COMMENT ON TABLE jobwork.setting_cloth_yarn_lines IS
  'Yarn consumption allocated to setting cloth using the job yarn recipe.';

COMMIT;

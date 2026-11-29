-- Yarn issue records and lines required by inventory issue/return workflows.
BEGIN;
CREATE SEQUENCE IF NOT EXISTS jobwork.yarn_issue_no_seq START WITH 1 INCREMENT BY 1 MINVALUE 1;

CREATE TABLE IF NOT EXISTS jobwork.yarn_issues (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  issue_no VARCHAR(50) NOT NULL DEFAULT ('YI-' || lpad(nextval('jobwork.yarn_issue_no_seq')::text, 6, '0')),
  issue_date DATE NOT NULL DEFAULT CURRENT_DATE,
  job_order_id UUID NOT NULL REFERENCES jobwork.job_orders(id) ON DELETE RESTRICT,
  status VARCHAR(30) NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','POSTED','CANCELLED')),
  notes TEXT,
  created_by UUID REFERENCES core.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT yarn_issues_no_unique UNIQUE (company_id, issue_no)
);

CREATE TABLE IF NOT EXISTS jobwork.yarn_issue_lines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  issue_id UUID NOT NULL REFERENCES jobwork.yarn_issues(id) ON DELETE CASCADE,
  yarn_lot_id UUID NOT NULL REFERENCES master.yarn_lots(id) ON DELETE RESTRICT,
  location_id UUID NOT NULL REFERENCES master.locations(id) ON DELETE RESTRICT,
  yarn_id UUID NOT NULL REFERENCES master.yarns(id) ON DELETE RESTRICT,
  machine_id UUID REFERENCES master.machines(id) ON DELETE RESTRICT,
  quantity_kg NUMERIC(14,3) NOT NULL CHECK (quantity_kg > 0),
  remarks TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_yarn_issues_company ON jobwork.yarn_issues(company_id);
CREATE INDEX IF NOT EXISTS idx_yarn_issues_date ON jobwork.yarn_issues(company_id, issue_date);
CREATE INDEX IF NOT EXISTS idx_yarn_issues_job ON jobwork.yarn_issues(job_order_id);
CREATE INDEX IF NOT EXISTS idx_yarn_issues_status ON jobwork.yarn_issues(company_id, status);
CREATE INDEX IF NOT EXISTS idx_yarn_issue_lines_issue ON jobwork.yarn_issue_lines(issue_id);
CREATE INDEX IF NOT EXISTS idx_yarn_issue_lines_location ON jobwork.yarn_issue_lines(location_id);
CREATE INDEX IF NOT EXISTS idx_yarn_issue_lines_lot ON jobwork.yarn_issue_lines(yarn_lot_id);
CREATE INDEX IF NOT EXISTS idx_yarn_issue_lines_machine ON jobwork.yarn_issue_lines(machine_id);
CREATE INDEX IF NOT EXISTS idx_yarn_issue_lines_yarn ON jobwork.yarn_issue_lines(yarn_id);

CREATE OR REPLACE FUNCTION jobwork.validate_yarn_issue_line()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE lot_yarn_id UUID;
BEGIN
  SELECT yarn_id INTO lot_yarn_id FROM master.yarn_lots WHERE id=NEW.yarn_lot_id;
  IF lot_yarn_id IS NULL THEN
    RAISE EXCEPTION 'Yarn lot % does not exist', NEW.yarn_lot_id;
  END IF;
  IF lot_yarn_id <> NEW.yarn_id THEN
    RAISE EXCEPTION 'Yarn % does not belong to yarn lot %', NEW.yarn_id, NEW.yarn_lot_id;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION jobwork.yarn_issue_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at=now();
  RETURN NEW;
END;
$$;

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='jobwork' AND c.relname='yarn_issue_lines'
      AND t.tgname='trg_validate_yarn_issue_line' AND NOT t.tgisinternal
  ) THEN
    CREATE TRIGGER trg_validate_yarn_issue_line
      BEFORE INSERT OR UPDATE ON jobwork.yarn_issue_lines
      FOR EACH ROW EXECUTE FUNCTION jobwork.validate_yarn_issue_line();
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='jobwork' AND c.relname='yarn_issues'
      AND t.tgname='yarn_issues_updated_at' AND NOT t.tgisinternal
  ) THEN
    CREATE TRIGGER yarn_issues_updated_at
      BEFORE UPDATE ON jobwork.yarn_issues
      FOR EACH ROW EXECUTE FUNCTION jobwork.yarn_issue_updated_at();
  END IF;
END $$;
COMMIT;

-- Customer-owned fabric sales orders and their production progress.
BEGIN;
CREATE SEQUENCE IF NOT EXISTS production.fabric_sales_order_no_seq;
CREATE SEQUENCE IF NOT EXISTS production.fabric_sales_dispatch_no_seq;

CREATE TABLE IF NOT EXISTS production.fabric_sales_orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  order_no VARCHAR(60) NOT NULL,
  order_date DATE NOT NULL DEFAULT CURRENT_DATE,
  customer_id UUID NOT NULL REFERENCES master.parties(id) ON DELETE RESTRICT,
  fabric_id UUID NOT NULL REFERENCES master.fabrics(id) ON DELETE RESTRICT,
  gsm NUMERIC(10,2) NOT NULL CHECK (gsm > 0),
  order_quantity_kg NUMERIC(14,3) NOT NULL CHECK (order_quantity_kg > 0),
  rate_per_kg NUMERIC(14,2) CHECK (rate_per_kg IS NULL OR rate_per_kg >= 0),
  due_date DATE,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(company_id, order_no)
);
CREATE INDEX IF NOT EXISTS idx_fabric_sales_orders_customer_date
  ON production.fabric_sales_orders(company_id, customer_id, order_date DESC);

CREATE TABLE IF NOT EXISTS production.fabric_sales_yarn_requirements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES production.fabric_sales_orders(id) ON DELETE CASCADE,
  yarn_id UUID NOT NULL REFERENCES master.yarns(id) ON DELETE RESTRICT,
  planned_quantity_kg NUMERIC(14,3) NOT NULL CHECK (planned_quantity_kg > 0),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(order_id, yarn_id)
);

CREATE TABLE IF NOT EXISTS production.fabric_sales_progress (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES production.fabric_sales_orders(id) ON DELETE RESTRICT,
  event_type VARCHAR(24) NOT NULL CHECK (event_type IN (
    'YARN_PURCHASE','KNITTING','DYEING_SEND','DYEING_RECEIVE','FINISHING','DISPATCH'
  )),
  event_date DATE NOT NULL DEFAULT CURRENT_DATE,
  quantity_kg NUMERIC(14,3) NOT NULL CHECK (quantity_kg > 0),
  input_quantity_kg NUMERIC(14,3),
  yarn_requirement_id UUID REFERENCES production.fabric_sales_yarn_requirements(id) ON DELETE RESTRICT,
  related_event_id UUID REFERENCES production.fabric_sales_progress(id) ON DELETE RESTRICT,
  party_id UUID REFERENCES master.parties(id) ON DELETE RESTRICT,
  machine_id UUID REFERENCES master.machines(id) ON DELETE RESTRICT,
  unit_rate NUMERIC(14,4) CHECK (unit_rate IS NULL OR unit_rate >= 0),
  label VARCHAR(150),
  reference_no VARCHAR(100),
  color_name VARCHAR(100),
  transporter VARCHAR(150),
  vehicle_no VARCHAR(40),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((event_type='FINISHING' AND input_quantity_kg > 0 AND quantity_kg <= input_quantity_kg)
    OR (event_type <> 'FINISHING' AND input_quantity_kg IS NULL)),
  CHECK ((event_type='YARN_PURCHASE' AND yarn_requirement_id IS NOT NULL AND party_id IS NOT NULL)
    OR (event_type <> 'YARN_PURCHASE' AND yarn_requirement_id IS NULL)),
  CHECK ((event_type='DYEING_RECEIVE' AND related_event_id IS NOT NULL)
    OR (event_type <> 'DYEING_RECEIVE' AND related_event_id IS NULL))
);
CREATE INDEX IF NOT EXISTS idx_fabric_sales_progress_order_date
  ON production.fabric_sales_progress(order_id, event_date DESC, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_fabric_sales_progress_related
  ON production.fabric_sales_progress(related_event_id);
COMMIT;

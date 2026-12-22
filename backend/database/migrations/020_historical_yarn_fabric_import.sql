BEGIN;

CREATE SCHEMA IF NOT EXISTS imports;

CREATE TABLE IF NOT EXISTS imports.yarn_fabric_statement_batches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  source_file TEXT NOT NULL,
  source_sha256 CHAR(64) NOT NULL,
  period_start DATE NOT NULL,
  period_end DATE NOT NULL,
  import_mode VARCHAR(40) NOT NULL DEFAULT 'HISTORICAL_STATEMENT'
    CHECK (import_mode='HISTORICAL_STATEMENT'),
  record_count INTEGER NOT NULL DEFAULT 0 CHECK (record_count >= 0),
  purchase_order_count INTEGER NOT NULL DEFAULT 0 CHECK (purchase_order_count >= 0),
  summary_count INTEGER NOT NULL DEFAULT 0 CHECK (summary_count >= 0),
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  imported_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT yarn_fabric_statement_batches_hash_unique
    UNIQUE (company_id, financial_year_id, source_sha256),
  CONSTRAINT yarn_fabric_statement_batches_period_check
    CHECK (period_end >= period_start)
);

CREATE TABLE IF NOT EXISTS imports.yarn_fabric_purchase_orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id UUID NOT NULL REFERENCES imports.yarn_fabric_statement_batches(id) ON DELETE RESTRICT,
  po_no VARCHAR(50) NOT NULL,
  po_date DATE NOT NULL,
  supplier_name TEXT,
  supplier_challan_no TEXT,
  source_sheet TEXT NOT NULL,
  line_count INTEGER NOT NULL CHECK (line_count > 0),
  quantity_kg NUMERIC(18,4) NOT NULL CHECK (quantity_kg >= 0),
  total_amount NUMERIC(18,2),
  source_rows JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT yarn_fabric_purchase_orders_no_unique UNIQUE (batch_id, po_no)
);

CREATE TABLE IF NOT EXISTS imports.yarn_fabric_statement_rows (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id UUID NOT NULL REFERENCES imports.yarn_fabric_statement_batches(id) ON DELETE RESTRICT,
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  purchase_order_id UUID REFERENCES imports.yarn_fabric_purchase_orders(id) ON DELETE RESTRICT,
  sheet_name TEXT NOT NULL,
  source_section TEXT NOT NULL,
  source_row INTEGER NOT NULL CHECK (source_row > 0),
  record_type VARCHAR(32) NOT NULL CHECK (record_type IN (
    'YARN_PURCHASE','YARN_SENT','YARN_RETURN','FABRIC_SENT','FABRIC_RECEIVED'
  )),
  transaction_date DATE NOT NULL,
  counterparty_name TEXT NOT NULL,
  challan_no TEXT,
  yarn_count TEXT,
  shade TEXT,
  lot_no TEXT,
  box_count NUMERIC(14,4),
  program TEXT,
  fabric_item TEXT,
  roll_count NUMERIC(14,4),
  quantity_kg NUMERIC(18,4) NOT NULL CHECK (quantity_kg > 0),
  invoice_item TEXT,
  invoice_qty NUMERIC(18,4),
  rate NUMERIC(18,4),
  subtotal NUMERIC(18,2),
  gst_amount NUMERIC(18,2),
  total_amount NUMERIC(18,2),
  billing_status TEXT,
  raw_row JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT yarn_fabric_statement_rows_source_unique
    UNIQUE (batch_id, sheet_name, source_row, record_type)
);

CREATE TABLE IF NOT EXISTS imports.yarn_fabric_statement_summaries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id UUID NOT NULL REFERENCES imports.yarn_fabric_statement_batches(id) ON DELETE RESTRICT,
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  sheet_name TEXT NOT NULL,
  report_month DATE NOT NULL,
  source_title_row INTEGER NOT NULL CHECK (source_title_row > 0),
  source_header_row INTEGER NOT NULL CHECK (source_header_row > 0),
  source_row INTEGER NOT NULL CHECK (source_row > 0),
  opening_yarn_balance_kg NUMERIC(18,4),
  opening_fabric_balance_kg NUMERIC(18,4),
  receipt_kg NUMERIC(18,4),
  yarn_sent_kg NUMERIC(18,4),
  fabric_sent_kg NUMERIC(18,4),
  fabric_received_kg NUMERIC(18,4),
  fabric_dish_kg NUMERIC(18,4),
  yarn_return_kg NUMERIC(18,4),
  shortage_kg NUMERIC(18,4),
  balance_kg NUMERIC(18,4),
  source_headers JSONB NOT NULL,
  raw_row JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT yarn_fabric_statement_summaries_source_unique
    UNIQUE (batch_id, sheet_name, report_month, source_row)
);

CREATE INDEX IF NOT EXISTS idx_yarn_fabric_statement_rows_company_date
  ON imports.yarn_fabric_statement_rows(company_id, financial_year_id, transaction_date);
CREATE INDEX IF NOT EXISTS idx_yarn_fabric_statement_rows_type_date
  ON imports.yarn_fabric_statement_rows(company_id, financial_year_id, record_type, transaction_date);
CREATE INDEX IF NOT EXISTS idx_yarn_fabric_statement_rows_counterparty
  ON imports.yarn_fabric_statement_rows(company_id, financial_year_id, counterparty_name);
CREATE INDEX IF NOT EXISTS idx_yarn_fabric_statement_rows_po
  ON imports.yarn_fabric_statement_rows(purchase_order_id);
CREATE INDEX IF NOT EXISTS idx_yarn_fabric_statement_summaries_month
  ON imports.yarn_fabric_statement_summaries(company_id, financial_year_id, report_month);

COMMENT ON TABLE imports.yarn_fabric_statement_rows IS
  'Historical yarn and fabric rows imported from workbook statements. These are archival records and do not change live inventory.';
COMMENT ON TABLE imports.yarn_fabric_purchase_orders IS
  'Generated PO references grouped for historical purchase lines; separate from live inventory transactions.';

COMMIT;
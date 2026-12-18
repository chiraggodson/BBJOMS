# Database setup

`setup_fresh_v2.psql` is the ordered schema setup for a **new, empty** BBJOMS 2.0 database. Run it with `psql -d YOUR_DATABASE -f setup_fresh_v2.psql` from `backend/database`. It uses the versioned core, master, factory, yarn, jobwork, return, and production SQL files.

Do not run the fresh setup against a database that already contains BBJOMS data. Back up an existing database and verify which schema scripts have already been applied before running any migration. The app does not apply migrations at startup.

The older `migrations/001` through `005` files create a legacy default-schema model and are not the bootstrap chain for the current backend, which uses `core`, `master`, `jobwork`, `inventory`, and `production` schemas. Migrations `006` and `007` add yarn returns/setting cloth and finished-fabric lots/dispatch to the BBJOMS 2.0 foundation. The fresh setup includes both. Migration `007` does not assume previously produced fabric is still physically on hand; reconcile existing rolls before making them dispatchable. For an existing database, back it up and apply each migration that has not already been run, after verifying its schema version and state. The app does not apply migrations at startup.

Migrations `008_sampling.sql` and `009_sampling_manual_charges_and_production.sql` add the separate sampling register, manual per-yarn charges, and sample production tracking. Apply both to existing databases after backing up and confirming migrations 006 and 007 are present. The fresh setup includes them.

Migration `010_setting_cloth_schema_repair.sql` safely creates the setting-cloth tables for existing databases where that section of migration 006 was not installed. It is additive and safe to re-run.


Migration `011_machine_register_details.sql` adds machine name/type, Interlock and Sinker specifications, IR/SFT/MER/adjustment counts, and job Dia/SL fields used by the Machines register. It is included in fresh setup and can be applied to existing databases after backup.

Migration `012_design_library.sql` adds the Jacquard design library and links machines to a design. Apply it to existing databases after backing up, or use the updated fresh setup for a new database. Design files are stored under `backend/storage/designs`; include that folder in backend backups.

Migration `013_design_knit_categories.sql` separates designs into Sinker Jacquard and Interlock Jacquard groups, then user-defined knit types. Apply it after migration 012 and after assigning a Jacquard group and knit type to any designs already in the library. The migration stops safely if uncategorized design records remain.

Migration 014 adds Fabric Sales, a customer-owned order flow separate from knitting jobwork. Apply it after migration 013 on existing databases; the fresh setup includes it. Its yarn purchase entries are order progress records and do not post yarn receipts or change inventory balances.

Migration 015 adds machine feeder and dial/cylinder needle specifications plus the company needle catalog used by Inventory and the Machines register. Apply it to existing databases after migration 014; the fresh setup includes it.

Migration 016 adds the needle make/company name, butt number, and available quantity to the needle inventory. Apply it after migration 015 on existing databases; the fresh setup includes it.

Migration 017 adds job target delivery dates, the Yarn Required status, and status resumption when yarn shortages are resolved. Apply it after migration 016 on existing databases; the fresh setup includes it.

Migration 018 creates expiring login sessions and the built-in Manager, Production, Inventory, Dispatch, and Viewer roles. Apply it to an existing database before using the sign-in flow. Set `BOOTSTRAP_ADMIN_USERNAME` and `BOOTSTRAP_ADMIN_PASSWORD` in the backend environment before the first startup to create the initial administrator securely. The bootstrap account is created when the company has no active administrator.

Migration 019 adds personal and administrator-assigned user tasks. Apply it to existing databases after migration 018; the fresh setup includes it.

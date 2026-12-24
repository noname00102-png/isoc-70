# Multi-province architecture and migration plan — ISOC 70

Status: design / development branch only. No production database changes and no deployment.

## Decisions
- One shared Supabase project and one application, with strict row-level tenant isolation by province.
- Central office has cross-province read and comparison capability. Central writes are limited to central administration and explicit authorized operations.
- A province sees and manages only its own records.
- A new province starts as a join request and is unusable until central approval creates/activates its province record and initial province administrator.
- Existing data is assigned to **มุกดาหาร (MDH)** automatically during the eventual approved migration. No existing row is to be deleted or rewritten except adding the tenant key and required relationship metadata.

## Product and operating principles (confirmed)

### Mukdahan is the system owner and master template
- The existing Mukdahan calendar-management application is the single product baseline for all provinces. Preserve its workflows, screens, business rules, calculations, reports, and operational capabilities unless a separately reviewed change is approved.
- This is one shared application and one common feature set, not separate provincial forks.
- Enhancements to the common application must be regression-tested against Mukdahan and the other tenant contexts before release.

### Each province owns and enters its own operational data
- Mukdahan retains its existing records and remains the baseline tenant.
- Yasothon (YST), Kalasin (KSN), and any future province start with their own empty operational data space and enter/import their own verified information.
- Do not clone Mukdahan's personnel, vehicle registrations, budgets, projects, plans, calendar entries, fuel/allowance transactions, or other operational records into another province.
- Province-owned setup data includes, at minimum: vehicle registry, budget/resource information, personnel/force strength, projects/plans, and calendar/operational records.
- Reusable application structure (screens, workflows, validation rules, report formats, and centrally governed reference lists) may be shared. Clearly classify each reference list as global read-only or province-maintained before implementation.

### Province onboarding is initiated only by Mukdahan
- Only an authorized Mukdahan system-owner administrator may submit a request to register/add another province.
- A prospective province cannot self-register, create its own tenant, or grant itself access.
- The onboarding request records the target province, unique province code, submitting Mukdahan administrator, timestamp, and review/activation status.
- The new province becomes usable only after the configured approval/activation checks are complete and its initial provincial administrator/memberships are provisioned.
- After activation, the new province administrator may manage that province's users and its own data, but may not add another province.
- Enforce this rule server-side (database authorization/RLS and trusted onboarding workflow), not merely by hiding a button in the UI. Record an audit trail for submission, approval, activation, suspension, and rejection.
- Existing YST and KSN selections remain development/test tenant scenarios only; they are not authorization to create production tenants or accounts.

### Province access and central visibility
- Provincial users can read and manage only their own province's records, according to their assigned role.
- Mukdahan's designated system-owner administrators can initiate province onboarding and manage shared system configuration. They do not automatically gain unrestricted access to every province's sensitive operational records unless separately granted an explicit cross-province role.
- Cross-province overview/comparison is available only to explicitly authorized central/oversight roles, and must be read-only by default. Any cross-province write capability requires a separately defined permission and audit event.

## Database model
- `provinces`: province identity, unique code, lifecycle status, approval metadata.
- `central_admins`: central-level authorization, separate from provincial roles.
- `province_memberships`: user-to-province membership and role (province_admin, recorder, executive, viewer), with status.
- `province_join_requests`: requested province, requester, review state, reviewer and decision.
- `province_settings`: per-province configuration in JSONB.
- Add `province_id` to every tenant-owned table and join table. Initial inventory:
  `personnel`, `vehicles`, `projects`, `plans`, `plan_personnel`, `fuel_transactions`,
  `allowance_transactions`, `personnel_duty_cycles`, `personnel_orders`,
  `personnel_order_personnel`, `project_user_access`, `audit_logs`, `fuel_allocations`,
  `fuel_refills`, `fuel_diesel_prices`, `vehicle_usage_periods`, `vehicle_usage_logs`,
  `vehicle_driver_roster`, `vehicle_user_roster`.
- `user_roles` remains identity/legacy-role mapping during transition; provincial authorization comes from `province_memberships`. Do not broaden old roles to imply central access.
- `login_history` is security telemetry rather than operational province data. Keep access restricted; optionally add province attribution only if a reliable membership snapshot is available at event time.

## Test provinces and test topology
The user has selected these two provinces as the non-production isolation test tenants:
1. **ยโสธร** — test code `YST`
2. **กาฬสินธุ์** — test code `KSN`

The test environment must contain three distinct tenant contexts:
- **มุกดาหาร (MDH)** — existing-data migration and baseline regression test.
- **ยโสธร (YST)** — synthetic test tenant with synthetic users and records only.
- **กาฬสินธุ์ (KSN)** — synthetic test tenant with synthetic users and records only.

Do not copy real personnel, operational, vehicle, financial, or user data from Mukdahan into YST or KSN. Create clearly synthetic fixtures for the two test tenants. Use separate test identities for each province and at least one central administrator identity. The YST and KSN records must be created only in an isolated development/test database after it is provisioned and verified; do not add them as active production province rows through the draft migration. This selection defines the test cases, not authorization to create production province records.

Minimum isolation test matrix:
- YST user can read/write only YST rows; cannot select, insert against, update, or delete MDH/KSN rows.
- KSN user can read/write only KSN rows; cannot select, insert against, update, or delete MDH/YST rows.
- MDH user can read/write only MDH rows; cannot access YST/KSN rows.
- Central administrator can read and compare all three tenants; writes require the explicit central permission for the operation.
- Cross-tenant foreign-key attempts (for example, YST plan linked to KSN vehicle/personnel) must fail at the database layer.
- Repeat the tests through direct API/PostgREST calls, RPCs, nested relations, exports, triggers, audit logs and storage—not only through the UI.

## Integrity and isolation requirements
1. Use tenant-aware helper functions based on `auth.uid()`, active membership and central-admin membership. Do not trust a client-supplied province_id.
2. Rewrite every RLS policy for SELECT/INSERT/UPDATE/DELETE; a frontend filter is not a security boundary.
3. Enforce same-province references with composite unique keys and composite foreign keys, e.g. child (province_id, plan_id) -> plans (province_id,id). Apply to all parent-child links and join tables.
4. Review SECURITY DEFINER functions and triggers. Current functions such as `can_view_plan`, `can_manage_plan`, `has_project_access`, `guard_fuel_refill_2570`, `guard_vehicle_usage_log`, and audit triggers must become tenant-aware and retain fixed search_path.
5. Existing policies include broad authenticated reads for fuel allocations/prices/refills, vehicles, rosters, vehicle usage logs/periods and projects. These are incompatible with strict isolation until rewritten.
6. Treat shared reference data explicitly. Fuel diesel prices, if intended to be national, must be modeled as central read-only reference data; otherwise make them province-scoped. Do not leave this ambiguous.

## Migration sequence
1. **Inventory and baseline** — capture table/column/FK/index/trigger/policy/function/storage inventories and row counts; take a restorable backup. Confirm every table's tenant ownership.
2. **Additive schema** — create province governance tables and nullable province_id columns. Seed MDH as the initial active province. No policy cutover yet.
3. **Backfill** — assign every pre-existing tenant-owned row to MDH. Backfill join tables from their parent records, not by arbitrary defaults. Set audit log province from referenced table/record where resolvable; unresolved historic events remain null/restricted pending review.
4. **Integrity hardening** — validate no null province IDs, no cross-province references, no orphan records; add composite unique constraints/FKs; only then set NOT NULL on required tenant-owned tables.
5. **Authorization and RLS** — deploy tenant helper functions and replace policies table-by-table. Ensure central admins can read all provinces while province members cannot read another province. Validate writes against membership and role.
6. **Application changes** — province context selector for central users; province context locked to membership for provincial users; approval workflow; province-aware CRUD, reports and dashboards. Never trust browser local state as authorization.
7. **Verification / pilot** — run the MDH baseline regression and the YST/KSN isolation test matrix in the isolated test environment. Test read/write/update/delete, nested joins, exports, RPCs, triggers, storage objects and audit visibility.
8. **Cutover** — only after explicit approval, backup verification, sign-off and maintenance window. Deploy app and apply migrations as separate controlled actions.

## Current-schema findings to address before production migration
- Existing RLS is enabled, but this is not sufficient for tenant isolation.
- Broad policies currently permit authenticated reads on several operational tables.
- SECURITY DEFINER routines perform plan, project, fuel and vehicle-use checks without province context.
- Several join/child tables need composite same-province relationship enforcement.
- Existing row inventory included 4 plans, 19 plan_personnel rows, 78 audit_logs rows, 18 login_history rows, 1 vehicle_usage_log row and 1 vehicle_driver_roster row at the time of inspection; some core tables returned 0 rows. Recheck immediately before migration.
- Existing role constraint is limited to admin, project_officer, personnel, personnel_officer; avoid changing it until role mapping and compatibility are tested.

## Rollback strategy
- Before cutover: remove only branch artifacts; production remains unchanged.
- After a future approved DB migration: rollback must be a separately tested migration restoring prior RLS/function definitions and application version. Do not drop province columns or delete assigned data as a quick rollback.
- Preserve immutable backup and migration logs.

## Deliverables in this branch
- `supabase/migrations/20261224000200_multi_province_foundation_draft.sql`: additive draft only; intentionally does not backfill data or replace RLS policies.
- This design and rollout plan.

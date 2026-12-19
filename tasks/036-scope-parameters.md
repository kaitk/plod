# 036: Parameters in a scope's prefix

Status: built (2026-12-19) as `plod::scope_param`; the reference row and tutorial page 7 are still to do

`rest::scope(cx, prefix)` matches one or more literal segments (`/v1`, `/api/v1`) and
narrows the router's path to the rest (`narrowed` in `middleware.goose`). An API whose
routes sit under a resource, such as snowtime's under
`/organizations/:organizationId`, can't scope them there: a stack such as
`member_routes` (task 035) needs the organization's id before the domain's routes match,
to check membership once for all of them.

## Questions

1. Decided (2026-12-19): `plod::scope_param(cx, "/organizations/:org") { org => ... }`,
   an `inline fn` beside `scope`: literal segments, then one `:name`, last. The block
   gets the parameter's segment, still encoded, for `plod::path_str` and
   `plod::path_int`; nested parameter scopes nest. It isn't `plod::param`, since
   goose-http's `matches` clears `r.params`. The middleware around the routes, such as
   `resolve_organization`, takes the value from the block's parameter.

2. Where goose-http's `http::Router` keeps parameters, and whether a route's
   `rest::on` inside the scope keeps or overwrites the scope's. A route's own `:id` and
   the scope's must both be readable, or the names must differ, said where.
3. The cost: a literal prefix compares bytes; a parameter makes the scope find a
   segment's end. Measured on a route behind a scope, with `bench/routes.sh` or tier R's
   instruction count, against the literal scope.
4. What a program does meanwhile: a literal scope (`/organizations`), then the stack
   reads the next segment itself and narrows past it. Whether that's good enough to be
   the answer, with a helper.
5. The generated router: OpenAPI paths repeat the prefix in every operation
   (`/organizations/{organizationId}/projects`). Whether the generator groups
   operations by a shared prefix with a parameter, so the stack wraps the group, or
   only by literal prefixes as now.
6. Whether it needs goose-http (a router call that narrows past a parameter), or fits
   in goose-rest over `http::Router` as `narrowed` does now.

## Acceptance criteria

- [ ] Each question answered here, with a minimal program for the ones that need one
      (question 1 is built and tested; 2 to 6 are answered in task 067, helper 5)
- [x] A recommendation: `plod::scope_param`. On macOS it costs 890 fewer instructions
      per request than tier B's chain, the same as the literal-scope workaround
      (`bench/routes.sh`, `org_*`); the Linux count is `bench/rest.sh count`'s org case
- [ ] If it's built: tests (`test/middleware/scope_param.goose`, done), the reference's
      `plod::scope` row, and tutorial page 7's scopes

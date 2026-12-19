# 5. Middleware and stacks

An application's middleware lives in `middleware.goose`, and its stacks, one per
audience, in `stacks.goose`. Every scope runs behind one stack.
[Middleware and scopes](../tutorial/07-middleware.md) explains how middleware and stacks
work and where each kind sits relative to `plod::routes`.

The code on this page is from [`middleware/`](middleware/).

## 5.1 Middleware is named by a verb

Name middleware for what it does: `authenticate`, `resolve_organization`,
`limit_rate`. Avoid participles such as `authed` or `rate_limited`, which describe the
resulting state. From [`middleware/middleware.goose`](middleware/middleware.goose):

```rust
// Runs F with the user the bearer token names, or fails with 401.
inline fn authenticate<F>(cx) {
    // The token, or 401 for a request that has none.
    plod::bearer(cx) { token =>
        var user: i64 = 0;
        for s in SESSIONS {
            if s.token == token { user = s.user; }
        }
        guard user != 0 else { plod::invalid_token(cx); }
        // F is the block the caller gave: the next middleware, or the route.
        F(users::User { id: user });
    };
}
```

The sessions it reads are the ones the `auth` domain's routes open
([Layout by domain](layout.md)); the program keeps them in a global.

<details>
<summary>The other middleware, <code>resolve_organization</code></summary>

From [`middleware/middleware.goose`](middleware/middleware.goose):

```rust
// Runs F with the user as a member of the organization the X-Organization
// header names, or fails with 403 not_a_member. A scope's prefix can't hold
// a parameter yet, so the organization's id comes from a header.
inline fn resolve_organization<F>(cx, user: users::User) {
    let value = plod::header_req(cx, "X-Organization");
    let organization = plod::int_of(cx, value, "X-Organization");
    var member = false;
    for s in SESSIONS {
        if s.user == user.id && s.organization == organization { member = true; }
    }
    guard member else { common::check(common::Error.NotAMember, cx); }
    F(members::Member { user: user.id, organization: organization });
}
```

</details>

A middleware runs code, and may answer instead of running its block. A verb says that
at the call site, `authenticate(cx) { user => ... }`, where a participle reads as a
condition already met.

## 5.2 A block's parameter is named for what it's given

The parameter of a middleware's or a stack's block is named for the value it's given:
`user` from `authenticate`, `member` from `resolve_organization`.

The block's code uses that name throughout, so the name says what the route may rely
on: a `member` is a user already checked against the organization.

## 5.3 A stack per audience

Write one stack for each audience the API has, and name it for that audience, singular,
with `_routes`: `public_routes`, `user_routes`, `member_routes`. From
[`middleware/stacks.goose`](middleware/stacks.goose):

```rust
// Routes anyone may call.
inline fn public_routes<F>(cx) {
    F();
}

// Routes a signed-in user calls.
inline fn user_routes<F>(cx) {
    authenticate(cx) { user => F(user); };
}

// Routes a member of the organization the request names calls.
inline fn member_routes<F>(cx) {
    authenticate(cx) { user =>
        resolve_organization(cx, user) { member => F(member); };
    };
}
```

Who may call a route decides what runs before it, so the audience is what tells two
stacks apart. A stack wraps routes as `plod::routes` does, and `_routes` says so where
it's called. Never name a stack `api` or another word that fits every route: it says
nothing about who calls them, and `api` is also the generated file's namespace
([Run it](../generator.md#1-run-it)).

A parameter in a scope's prefix, such as `/organizations/:id`, isn't supported yet, so
the member routes can't take the organization from their path. Until it is, the program
scopes them under `/organization`, and `resolve_organization` reads the organization's
id from the `X-Organization` header with `plod::header`.

## 5.4 Every scope behind one stack

Each scope's routes, public ones included, run behind exactly one stack, inside the
request's one route, which `plod::routes` opens: a fail from any depth inside, a stack's
401 or a rule's 422, is answered there. `public_routes` runs nothing yet, and names the
audience all the same. `dispatch.goose` names each scope's stack, as
[All routing in one file](layout.md#26-all-routing-in-one-file) shows:
`public_routes(cx) { ... }` around `/health`, `user_routes` around `/settings`, and
`member_routes` around `/organization`.

Each route's audience is then named where its scope is, and a scope without a stack
stands out in review.

Middleware that every answer gets, such as `timed` and `cors`, goes once around
`plod::routes`, not in each stack, so that the 404s of `plod::routes` get it too.
From [`middleware/main.goose`](middleware/main.goose):

```rust
    plod::timed(cx) {
        plod::cors(cx, plod::Cors { origins: "https://app.example", .. }) {
            plod::routes(cx) { cx =>
```

## 5.5 Where middleware and stacks live

Keep the middleware in `middleware.goose` and the stacks in `stacks.goose`, beside
`dispatch.goose` ([Layout by domain](layout.md)).

These two files show who may call each route, so a security reviewer can read them in full.

---

[Best practices](README.md) · Previous: [Errors](errors.md) · Next:
[Lanes and jobs](lanes.md)

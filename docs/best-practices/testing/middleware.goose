// The program's middleware: who sent a request.
import std;
import http;
import plod;

// Who each token belongs to, in place of a session store.
struct Session { token: const u8[:], user: i64 }

let SESSIONS = [Session { token: "ada", user: 1 }, Session { token: "grace", user: 2 }];

// Runs F with the id of the user the bearer token names, or fails with 401.
inline fn authenticate<F>(cx) {
    cx.bearer() { token =>
        var user: i64 = 0;
        for s in SESSIONS {
            if s.token == token { user = s.user; }
        }
        guard user != 0 else { cx.invalid_token(); }
        F(user);
    };
}

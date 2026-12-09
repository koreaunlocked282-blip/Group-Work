# Production security test plan

Status: **planned, not executed.** No test below has been run against production. Run them only with the owner's authorization, against the production origin, using test data that the owner has approved.

## Prerequisites
- Production Turnstile site key in `index.html` or the build environment (`VITE_TURNSTILE_SITE_KEY`). The Cloudflare test key must not be used.
- Production Turnstile secret, `APP_ENV=production`, and `ALLOWED_ORIGINS` set to the exact production origin, all in Supabase Edge Function secrets.
- A test account and test reports, clearly marked, that can be deleted afterwards.

## Tests

| ID | Test | Expected result | Status |
|---|---|---|---|
| T1 | Submit a report from the production origin with a valid Turnstile token | HTTP 200 and a case code | Not run |
| T2 | Submit with a missing or invalid Turnstile token | Refused (`captcha_failed`); nothing stored | Not run |
| T3 | Submit with a Turnstile token but a disallowed `Origin` header | Refused by CORS | Not run |
| T4 | Track a case with a correct code and secret, then with a wrong secret | Correct: details returned. Wrong: not found. | Not run |
| T5 | Spoof-resistance: send a client-supplied `CF-Connecting-IP` and forwarded headers | Rate-limit key unchanged. Request may be blocked by Cloudflare (error 1000), which must be recorded. | Blocked in G2; re-test from an allowed client |
| T6 | Browser CORS preflight for each Edge Function from the production origin | Allowed origin accepted; other origins refused | Not run (G3) |
| T7 | Upload an evidence file whose name says `.jpg` but whose content is not an image | Refused by file signature check | Not run |
| T8 | Upload an oversized file (over 10 MB) | Refused | Not run |
| T9 | Confirm evidence files are not reachable with the public anon key | Storage access denied | Not run |
| T10 | Moderator preview link expires after about 5 minutes | Link refused after expiry | Not run |
| T11 | Non-admin calls an admin function | Refused | Not run |
| T12 | AI assistant responds on production and respects its rate limits | Response received; limit enforced | Not run |
| T13 | Content-Security-Policy report-only violations recorded in the browser console for each page | Violation list captured for the inline-script refactor | Not run |

## Cleanup
- Remove the four rate-limit test rows recorded in `docs/security-gates.md` before production.
- Delete all test reports, comments and feature requests created during testing.

## Results
Record each result, date and tester here after execution. Do not record secrets, keys or personal data.

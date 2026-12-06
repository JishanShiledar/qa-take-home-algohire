# QA Engineer take-home – Algohire

Jishan Shiledar · tested 6 December 2026 (IST)

**Walkthrough video (3 min):** TODO-paste-Google-Drive-link

## What's in here

| Part | What | Where |
|---|---|---|
| 1, 2, 4, 6, 7 | Report – product brief, exploratory sessions, API findings, 15 bug reports, test strategy | [report/report.pdf](report/report.pdf) (source: [report.md](report/report.md)) |
| 3 | 35 test cases, 8 marked "automate first" with reasons, last result column | [test-cases/test-cases.csv](test-cases/test-cases.csv) |
| 4 | Postman collection – 30 requests in 4 folders (chained flow, auth, negative/edge, website API) | [api/collection.json](api/collection.json) |
| 4 | Environment file, values blank – fill `username` / `password` locally | [api/environment.example.json](api/environment.example.json) |
| 5 | Dataset + all queries, data audit (A01–A22), data → API, bug report | [sql/setup.sql](sql/setup.sql), [sql/queries.sql](sql/queries.sql) |
| 5 | Live fiddle (PostgreSQL 18) | https://www.db-fiddle.com/f/nrCXw54GUsh9gKnvkHCpNh/0 |
| 6 | Evidence – screenshots named after test / bug ids | [evidence/](evidence/) (`api/`, `sql/`, `exploratory/`) |

## Scope
- **Website:** https://automationintesting.online – public site and admin area (hosted version, not run locally)
- **API:** https://restful-booker.herokuapp.com ([docs](https://restful-booker.herokuapp.com/apidoc/index.html)) and the website's own `/ui-api/` calls
- **Data:** the dataset from the brief on db-fiddle, PostgreSQL 18
- **Not done:** load/security testing (not allowed), bonus automation (ran out of time), a full third exploratory session (see report, Part 2)

## Environment

| | |
|---|---|
| OS / device | Windows 11 Home, laptop |
| Browser | Chrome 158.0.8127.108, incognito; mobile checks with DevTools device toolbar at 446×621 |
| API tool | Postman desktop app |
| SQL | db-fiddle.com, PostgreSQL 18 |
| Dates | 6 December 2026, ~18:45–23:00 IST |

## Running the API collection
1. Import `api/collection.json` and `api/environment.example.json` into Postman.
2. In the environment, put the username and password from the restful-booker docs in **Current value** (never Initial value), select the environment.
3. Run folder **1 – Chained flow** (all green). Folders 2–3 test what *should* happen, so red tests there are findings (see report, Part 4).

Both sites reset their data every few minutes – every request that needs data creates its own first.

## AI tools used
Used an AI assistant to help plan the work, draft SQL queries, the Postman test scripts, the test case list and the report structure.
Every query was run by me on db-fiddle and checked against the data; every API result and bug comes from my own runs, with screenshots.
Checking caught real mistakes: one SQL query counted 31 nights for empty rooms, two auth tests used an expired token, and a "double booking" turned out to be an environment reset – all fixed or withdrawn.

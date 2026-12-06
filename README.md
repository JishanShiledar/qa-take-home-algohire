# QA take-home - Algohire

By Jishan Shiledar. Tested on 6 December 2026 (IST).

Video walkthrough (under 3 min): https://drive.google.com/file/d/1MCDzrdziyqxzONHP7DXdDDXvO156FOwF/view?usp=sharing

## Files

| Part | What it is | File |
|---|---|---|
| 1, 2, 4, 6, 7 | Report: product brief, exploratory sessions, API findings, 15 bug reports, test strategy | [report/report.pdf](report/report.pdf) (same text in [report.md](report/report.md)) |
| 3 | 35 test cases. 8 are marked "automate first" with the reason. Last column has the result when I ran it | [test-cases/test-cases.csv](test-cases/test-cases.csv) |
| 4 | Postman collection, 30 requests in 4 folders | [api/collection.json](api/collection.json) |
| 4 | Postman environment with empty username and password | [api/environment.example.json](api/environment.example.json) |
| 5 | The dataset and all my SQL queries with notes | [sql/setup.sql](sql/setup.sql), [sql/queries.sql](sql/queries.sql) |
| 5 | Same queries on db-fiddle (PostgreSQL 18) | https://www.db-fiddle.com/f/nrCXw54GUsh9gKnvkHCpNh/0 |
| 6 | Screenshots. File names match the test or bug id | [evidence/](evidence/) |

## What I tested
- Website: https://automationintesting.online, the public pages and the admin area. I used the hosted site, not a local copy.
- API: https://restful-booker.herokuapp.com and the website's own /ui-api calls.
- Data: the dataset from the brief, on db-fiddle with PostgreSQL 18.
- Not done: load and security testing (not allowed), the bonus automation (no time left), and a full third exploratory session (explained in the report).

## My setup
- Windows 11 Home laptop
- Chrome 158.0.8127.108 in an incognito window. Mobile checks with the DevTools device toolbar at 446 x 621
- Postman desktop app
- db-fiddle.com, PostgreSQL 18
- 6 December 2026, about 18:45 to 23:00 IST

## How to run the Postman collection
1. Import api/collection.json and api/environment.example.json into Postman.
2. Open the environment and type the username and password from the restful-booker docs into "Current value" (not "Initial value"). Select the environment.
3. Run folder "1 - Chained flow". Everything should pass.
4. Folders 2 and 3 test what the API should do. A failed test there is a finding, see Part 4 of the report.

Both sites reset their data every few minutes, so every request that needs a booking makes its own first.

## AI tools
I used an AI assistant to help plan the work and to draft the SQL, the Postman test scripts, the test case list and the report layout.
I ran every query myself on db-fiddle and checked the output against the data. Every API result and bug comes from my own runs, with screenshots.
Checking found real mistakes, which I fixed or removed: one query counted 31 nights for empty rooms, two auth tests used an expired token, and a "double booking" turned out to be the site resetting.

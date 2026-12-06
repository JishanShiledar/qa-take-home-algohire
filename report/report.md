# QA Take-Home Report – Algohire

**Jishan Shiledar** · 5–6 December 2026

**Environment (applies to everything below unless a finding says otherwise)**

| | |
|---|---|
| OS / device | Windows 11 Home, laptop |
| Browser | Chrome 158.0.8127.108, incognito window; mobile checks with DevTools device toolbar (446×621) |
| API tool | Postman desktop, collection in `api/collection.json` |
| SQL | db-fiddle.com, PostgreSQL 18 – https://www.db-fiddle.com/f/nrCXw54GUsh9gKnvkHCpNh/0 |
| Website | hosted version, automationintesting.online (not run locally) |
| Testing done | 6 Dec 2026, 18:45–23:00 IST |

---

## Part 1 – Product brief

Shady Meadows B&B is a small bed-and-breakfast site. Guests see the rooms, pick dates on a calendar and book; they can also send the owner a message. The owner logs in to an admin area to manage rooms, see bookings and read messages.

### Who uses it

| User | What they want |
|---|---|
| **Guest booking a stay** | See rooms and prices, pick dates, know the total, get a confirmed booking without phoning. |
| **Guest with a question** (not ready to book) | Ask about breakfast, parking, pets etc. through the contact form and get a reply. |
| **Guest with accessibility needs** | Find an accessible room and be able to use the site with a keyboard / screen reader. |
| **Owner / admin** | Keep rooms and prices up to date, see who is arriving when, never double book, answer messages quickly. |

### Core flows

```
Guest:  Home ──> Room card "Book Now" ──> Reservation page
                                            │  pick dates on calendar (price summary updates)
                                            │  "Reserve Now" ──> form (first/last name, email, phone)
                                            └─> POST /api/booking ──> "Booking Confirmed" (dates)
Guest:  Home ──> Contact form ──> POST /api/message ──> thank-you message
Owner:  /admin login ──> Rooms (create / edit / delete) ──> changes show on home page
                    ├──> Report / calendar of bookings
                    └──> Messages (unread count, open = mark read, delete)
```

### Top 5 risks (most harmful first)

1. **Double booking** – two guests confirmed for the same room and night. Guest turns up with no room, owner has to refund and loses reputation. Hardest to fix after the fact. *(Seen in the SQL data – room 1, bookings 1 and 2. On the live site the booking API did reject an overlapping booking with 409 – WS-04c-3.)*
2. **Wrong dates or price charged** – guest books/pays for nights they didn't mean. *(Found: selecting 12–14 Jan on the calendar books checkout 15 Jan, 3 nights.)*
3. **Bad data accepted by the API** – impossible dates, missing prices, checkout before checkin. Any other client (mobile app, partner) can create bookings the website would never allow, and reports/payments built on that data are wrong.
4. **Admin changes not reaching the public site** – owner changes a price or removes a room but guests still see the old one and book it.
5. **Lost guest messages** – a refund or cancellation request that never reaches the owner (SQL: message 3 from a guest that doesn't exist, unread).

### Assumptions
- Checkout day is free for the next guest (nights = checkout − checkin).
- Prices are in GBP per room per night; cleaning (£25) and service (£15) fees are per booking.
- No payment is taken on the site (booking response has no price/payment fields).
- The admin area is for one owner; there are no guest accounts.

### Questions for the product owner
1. When a guest selects 12–14 Jan, do they mean to leave on the 14th or the 15th?
2. Should the booking store the total price the guest saw (£340)? Right now nothing is stored.
3. Is a phone number mandatory? (Form says yes; the sample data has a guest without one.)
4. What happens on cancellation – who refunds, and how is the guest told?
5. Should "accessible" rooms be shown/filterable for guests? The API returns the flag but the page never shows it.

---

## Part 2 – Exploratory testing

### Session 1 – Admin area
- **Time:** 21:40 – 22:20, 6 Dec 2026 (40 min)
- **Charter:** Explore the admin area (login, rooms, report, messages) to check that what the owner sees and changes agrees with the public site.
- **Heuristic:** state-based thinking (create → edit → delete, unread → read, logged in → logged out) + "admin change reaches the public site".
- **What I tried:** wrong then correct login; Report calendar for my bookings; created room 909 (Twin, accessible, £120, WiFi+TV); checked the homepage and its `room` API call; sent a contact message and opened it in Messages; deleted room 909; logged out and opened `/admin/rooms` directly.
- **What I saw:**
  - Wrong password → "Invalid credentials" (good). The header shows a **Logout** button on the login page before anyone has logged in, and again after logging out.
  - My bookings from 21:15–21:35 were gone from the Report at 21:44 and I was logged out – the environment resets roughly every 10–20 minutes. Booking ids restarting (9 then 5) confirmed it.
  - Room 909 was created and returned by `GET /room` on the homepage, but **the homepage still showed only the 3 original rooms**.
  - The API returned room 909 as `"roomName": " 909"` (leading space) with `"description": "Please enter a description for this room"` – the form has no description field, so placeholder text is stored as data.
  - Message arrived, opening it greys it out (read). Once the unread badge said **1** while 4 bold (unread) messages were listed – other testers may have been adding messages at the same moment, so I've noted it but not raised it as a bug.
  - Delete room → gone from admin and homepage. After logout `/admin/rooms` sends you to login (good).
- **What surprised me:** how often the data resets – it cost me the double-booking check (see Part 4).
- **Bugs/questions raised:** BUG-08, BUG-13, BUG-14; question: should rooms have a description field?
- **Covered:** login, rooms create/delete, report, messages, logout. **Skipped:** room edit, branding page, deleting messages, admin on mobile.

### Session 2 – Public booking through DevTools (screen vs API)
- **Time:** 20:15 – 21:40, 6 Dec 2026 (included replaying the captured requests in Postman)
- **Charter:** Explore the booking and contact flows with the Network tab open, to see whether what the screen shows agrees with what the API sends and returns.
- **Heuristic:** SFDIPOT (Data, Interfaces) + boundary values on the form fields.
- **What I tried:** compared the `room` response with the room cards; booked room 1 with invalid and then valid made-up data; captured `POST /ui-api/booking` and replayed it in Postman with changed values (WS-04a–d).
- **What I saw:**
  - `GET /api/room` returns 3 rooms (101 Single £100, 102 Double £150, 103 Suite £225), all `accessible: true`. The cards match on type/price/features, but the page never tells guests a room is accessible.
  - `room` and `branding` are both requested twice on one page load.
  - Every invalid submit goes to the server and comes back 400; the server's raw messages are shown to the guest ("size must be between 3 and 18") with no field names, in a different order from the form.
  - Selecting 12–14 Jan created a booking 12 → 15 Jan (3 nights, £340). Nothing on the calendar says which day is checkout.
  - The address bar keeps `checkin=2026-12-06&checkout=2026-12-07` after choosing other dates.
  - Booking response (bookingid 5) has no price at all – the £340 total only lives in the browser.
- **What surprised me:** the extra night; that the total price is never sent to the server.
- **Bugs/questions raised:** BUG-09, BUG-10, BUG-11, BUG-12, BUG-15; questions 1, 2, 5 above.
- **Covered:** booking form, calendar, room list, booking API. **Skipped:** payment (doesn't exist), other rooms' calendars, browsers other than Chrome.

### Session 3 – Public site UI, mobile and accessibility
- **Honest note:** I ran out of time to do this as a separate 45-minute session. What's below was collected during sessions 1 and 2 (I used mobile width, 446×621, for most of session 2). It's a partial session, not a full one.
- **Charter:** Explore the public pages at mobile width and look for layout, state and accessibility problems.
- **Heuristic:** UI consistency + "what state is the page in" (logged in/out, loading, error).
- **What I saw:**
  - Home, reservation page, calendar and booking form fit at 446px with no horizontal scroll.
  - Calendar label for unavailable dates is cut to "Una..." at mobile width.
  - Booking form fields show only an icon, no visible label – a screen reader user or anyone unsure of the icon doesn't know which field is which (needs checking with a screen reader).
  - Errors are all in one box above the price summary, not next to the field, and they don't say which field (BUG-11).
  - Admin login page shows Logout when logged out (BUG-14).
- **Skipped (to do next):** keyboard-only booking, Lighthouse accessibility audit, screen reader, slow network/loading states, other browsers.

---

## Part 4 – API testing (written findings)

Collection: `api/collection.json` (30 requests, 4 folders). Credentials are read from a Postman environment (`api/environment.example.json`, values blank). Run evidence: `evidence/api/CF-run*.png`, `AU-run*.png`, `NE-run*.png`, `WS-*.png`.

### Chained flow (folder 1) – 9 requests, 32/32 assertions passed
`ping → POST /auth (save token) → POST /booking (save bookingid) → GET → PUT → PATCH → GET ?firstname&lastname → DELETE → GET (404)`

Each step asserts the status code, the body (values match what was sent; PATCH leaves the other fields alone; search finds the id), the `Content-Type` header and response time < 3 s. Test data is unique per run (`lastname = Qa<timestamp>`, dates 30–33 days ahead), so it survives the API's data resets and other testers' data. First call after idle took ~2.3 s (Heroku cold start) – close to the 3 s limit, so this is the most likely flaky assertion.

### Authentication

| How | Where it's used | What I saw |
|---|---|---|
| `POST /auth` with JSON username + password → `{"token": "..."}` | getting a token | 200 with token (CF-02) |
| `Cookie: token=<token>` | PUT, PATCH, DELETE | works (CF-05, CF-06, CF-08) |
| `Authorization: Basic base64(user:pass)` | PUT, PATCH, DELETE | works (AU-05) |
| nothing | GET /booking, POST /booking | no auth needed – **anyone can create bookings** |

- **Missing auth** on PUT → **403 Forbidden** (AU-03). 401 would be the usual code.
- **Made-up token** → 403 (AU-04).
- **Valid token in the wrong place** (`Authorization: Bearer <token>`) → 403 (AU-06, fresh token fetched in the pre-request so the token itself was valid).
- **Wrong password** → **200** `{"reason":"Bad credentials"}` (AU-01); **empty body** → 200, same body (AU-02). A client checking only the status code thinks login worked.
- **Token lifetime:** a token created at 19:35 was refused at 19:43 (AU-07 got 403); with a fresh token the same request got 405. So tokens expire or are wiped within minutes – the docs don't say anything about this.
- How I checked: each claim is one request in folder 2 with its own assertion; the 403/200 responses are in `AU-run*.png` and `AU-01-*.png`.

### Differences between the API and its documentation

| # | Docs say | API does | Evidence |
|---|---|---|---|
| 1 | `GET /booking?checkin=` returns bookings with checkin **greater than or equal to** the date | A booking whose checkin **equals** the date is not returned (`[]`) | NE-09 – `NE-run-3.png` |
| 2 | `totalprice` is a **Number** | `"abc"` accepted with 200 and saved as `totalprice: null` | NE-05 – `NE-05-request/response.png` |
| 3 | Dates are `CCYY-MM-DD` | `2027-02-30` accepted and silently changed to `2027-03-02`; checkout was also 03-02 → zero-night booking | NE-06 – `NE-06-request/response.png` |
| 4 | firstname is a required field of the request | Missing firstname → **500 Internal Server Error**, not a 400 | NE-04 – `NE-run-1.png` |

Other API problems: checkout before checkin accepted (NE-02), negative price accepted (NE-03), DELETE of a booking that doesn't exist → 405 instead of 404 (AU-07), `Content-Type: text/plain` → 500 (NE-10).

### Website vs its own API
Captured `POST https://automationintesting.online/ui-api/booking` from the reservation page (`WS-04-payload.png`):
`{roomid: 1, firstname, lastname, depositpaid: false, email, phone, bookingdates: {checkin, checkout}}` → 201, bookingid 5.
Imported with "Copy as cURL" into Postman and replayed with one change at a time:

| Change | UI allows? | API result | Evidence |
|---|---|---|---|
| Baseline – new dates 20–22 Jan 2027 | yes | 201 Created | WS-04-replay |
| WS-04a checkout before checkin | no (calendar can't) | 409 `"Failed to create booking"` – rejected, but wrong code and no reason | WS-04a |
| WS-04b dates in the past (Jan 2025) | calendar starts at today | **201 Created** – booking in the past accepted | WS-04b |
| WS-04c same room and dates as an existing booking | no (dates unavailable) | **409** – correctly rejected | WS-04c-3 |
| WS-04d firstname "T", bad email, phone 123 | no (form errors) | 400 with the same messages as the form – correctly rejected | WS-04d |

**What the API accepts that the website wouldn't:** a booking in the past. Everything else I tried was rejected.

**A mistake I nearly made:** my first WS-04c replay got 201, which looked like a double booking. Sending the same request twice gave bookingid 9 and then bookingid **5** – the id went down, so the environment had reset between the two calls and the "existing" booking no longer existed. A third send, with the booking really there, got 409. So I'm **not** claiming a double booking on the live site; the 201s are explained by the reset (WS-04c-1, WS-04c-2, WS-04c-3).

### From data to API (Part 5.3)
- **SQL A01 checkout before checkin** – restful-booker accepts it: NE-02, `checkin 2027-03-05, checkout 2027-03-03` → 200 and saved.
- **SQL A07/A20 price not valid** – negative price accepted (NE-03 → 200) and `"abc"` saved as `null` (NE-05). The API also *creates* the zero-night problem from A02 when given an impossible date (NE-06).

---

## Part 6 – Bug reports

Severity = how bad it is for the guest/owner when it happens. Priority = how soon to fix, given how likely it is and who hits it.
Environment for all: Windows 11 Home laptop, Chrome 158.0.8127.108 (incognito), Postman desktop, 6 Dec 2026 (IST). Times are given per bug.

| ID | Kind | Title | Sev | Pri |
|---|---|---|---|---|
| BUG-01 | Data | Room 1 double-booked on 12–13 March | Critical | P1 |
| BUG-02 | API | Impossible date silently changed, creating a zero-night booking | High | P1 |
| BUG-03 | API | Room added in admin never appears on the homepage | High | P1 |
| BUG-04 | API | Price "abc" saved as null; negative price accepted | High | P2 |
| BUG-05 | API | Checkout before checkin accepted | High | P2 |
| BUG-06 | UX | Calendar selection books one more night than shown | High | P2 |
| BUG-07 | API (website) | Booking with dates in the past accepted | Medium | P2 |
| BUG-08 | API | Missing field or wrong content type → 500 server error | Medium | P2 |
| BUG-09 | Doc mismatch | `checkin` filter excludes the exact date | Medium | P3 |
| BUG-10 | API / auth | Failed login returns 200 OK | Medium | P3 |
| BUG-11 | UX | Booking errors don't say which field is wrong | Medium | P3 |
| BUG-12 | API (website) | Same 409 "Failed to create booking" for every failure | Low | P3 |
| BUG-13 | Data | New room stores placeholder text as description, room number not trimmed | Low | P3 |
| BUG-14 | UI | Logout button shown on the login page when logged out | Low | P4 |
| BUG-15 | Performance | Homepage requests `room` and `branding` twice | Low | P4 |

Non-obvious areas: BUG-03 (admin ↔ public site), BUG-06 (calendar state vs what's booked), BUG-07 (website vs its own API). From the API: BUG-02, 04, 05, 08, 09, 10. From the data: BUG-01.

---

### BUG-01 – Room 1 is double-booked for the nights of 12 and 13 March  *(Data)*
- **Where:** provided booking database, PostgreSQL 18 on db-fiddle, 6 Dec 2026 ~19:00.
- **Steps:** run `sql/setup.sql`, then query A03 in `sql/queries.sql`.
- **Actual:** bookings 1 (guest 1, 10→14 Mar) and 2 (guest 2, 12→15 Mar) are both `confirmed` for room 1. Booking 2 was also charged twice (A10, 7500 × 2).
- **Expected:** at most one active booking per room per night – the basic rule of any booking system; the website's calendar marks booked dates unavailable and its API rejects an overlap with 409 (WS-04c-3).
- **Severity Critical:** one guest arrives to no room, plus a refund. **Priority P1:** arrival is 11 days after "now", and nothing in the database stops it happening again.
- **Evidence:** `evidence/sql/A01-A03.png`, query A03.
- **Fix idea:** exclusion constraint on `(room_id, daterange(checkin, checkout))` for non-cancelled bookings; overlap check inside the booking transaction.

### BUG-02 – Impossible date silently changed, creating a zero-night booking  *(API)*
- **Where:** restful-booker API, Postman, 20:12.
- **Steps:** `POST /booking` with `"checkin": "2027-02-30", "checkout": "2027-03-02"` (NE-06).
- **Actual:** 200 OK, booking 856 saved with `checkin: "2027-03-02"`, `checkout: "2027-03-02"` – the date was rolled over and the stay is now zero nights.
- **Expected:** 400 – docs say dates are `CCYY-MM-DD`; 30 February is not a date. An API must never change data it was given without saying so.
- **Severity High:** corrupt booking saved with "success"; the guest's arrival date is wrong. **Priority P1:** any client typo produces it, and it's the same zero-night problem as SQL A02.
- **Evidence:** `evidence/api/NE-06-request.png`, `NE-06-response.png`.

### BUG-03 – Room created in admin is never shown to guests  *(API / integration)*
- **Where:** automationintesting.online, Chrome, 22:05–22:15.
- **Steps:** admin → Rooms → create room 909 (Twin, accessible, £120, WiFi+TV) → open homepage in a new tab, DevTools Network open.
- **Actual:** the homepage's `GET room` response contains room 909 (and another tester's room T-901), but the page shows only the three original rooms (Single, Double, Suite).
- **Expected:** every room the API returns is shown, so guests can book it (the brief: "admin changes reaching the public site").
- **Severity High:** owner adds a room and gets no bookings for it, without knowing why. **Priority P1:** affects every new room.
- **Evidence:** `evidence/exploratory/S1-05-room-created.png`, `S1-06-public-room.png`, `S1-06b-public-api-rooms.png`.

### BUG-04 – Non-number price saved as null; negative price accepted  *(API)*
- **Where:** restful-booker API, Postman, 20:02 / 20:12.
- **Steps:** `POST /booking` with `"totalprice": "abc"` (NE-05); and with `"totalprice": -500` (NE-03).
- **Actual:** both 200 OK. "abc" saved as `"totalprice": null`; −500 saved as is.
- **Expected:** 400 – docs say `totalprice` is a Number; a booking price can't be missing or negative.
- **Severity High:** bookings with no price or a refund-sized price feed into payments/reports. **Priority P2:** needs a bad client, but the same problem already exists in the data (SQL A07, A20).
- **Evidence:** `evidence/api/NE-05-request.png`, `NE-05-response.png`, `NE-run-1.png`.

### BUG-05 – Checkout before checkin accepted  *(API)*
- **Where:** restful-booker API, Postman, 20:02.
- **Steps:** `POST /booking` with `checkin 2027-03-05`, `checkout 2027-03-03` (NE-02).
- **Actual:** 200 OK, booking saved with negative length.
- **Expected:** 400 – a stay must end after it starts. Same problem as SQL A01 (booking 3).
- **Severity High:** impossible booking breaks availability and price calculations. **Priority P2.**
- **Evidence:** `evidence/api/NE-run-1.png`; SQL `A01-A03.png`.

### BUG-06 – Calendar books one more night than the guest selected  *(UX)*
- **Where:** reservation page, room 101, Chrome at 446px, 21:15.
- **Steps:** Book Now on room 101 → drag over 12, 13, 14 Jan 2027 → Reserve Now → fill valid made-up details → Reserve Now.
- **Actual:** booking created 12 → **15** Jan, price summary "£100 × 3 nights". Nothing on the calendar says which day is check-in or check-out. The address bar also keeps the old `checkin=2026-12-06&checkout=2026-12-07`.
- **Expected:** a guest who selects 12–14 should be able to see before paying whether they leave on the 14th or 15th (common booking-site pattern: separate check-in / check-out). Needs PO confirmation (question 1).
- **Severity High:** guest pays for a night they didn't want. **Priority P2:** affects every booking, but the total is shown before submitting.
- **Evidence:** `evidence/exploratory/WS-04-calendar-selection.png`, `WS-04-ui-confirmed.png`, `evidence/api/WS-04-payload.png`.

### BUG-07 – Website booking API accepts dates in the past  *(API – website vs its own API)*
- **Where:** `POST /ui-api/booking`, Postman replay of the captured browser request, 21:30.
- **Steps:** replay `WS-04-payload` with `"checkin": "2025-01-10", "checkout": "2025-01-12"`.
- **Actual:** 201 Created, booking saved.
- **Expected:** rejected – the calendar opens at today and guests book future stays; a past booking is meaningless and pollutes the owner's report.
- **Severity Medium**, **Priority P2.**
- **Evidence:** `evidence/api/WS-04b.png`.

### BUG-08 – Missing field or wrong content type gives 500  *(API)*
- **Steps:** `POST /booking` without `firstname` (NE-04); `POST /booking` with `Content-Type: text/plain` (NE-10).
- **Actual:** 500 Internal Server Error in both cases.
- **Expected:** 400 (or 415) telling the client what's wrong; a 5xx means the server crashed on bad input.
- **Severity Medium**, **Priority P2:** easy to hit, hides the real error, and 500s trigger alerts/retries.
- **Evidence:** `evidence/api/NE-run-1.png`, `NE-run-3.png`.

### BUG-09 – `checkin` filter leaves out bookings on the exact date  *(Documentation mismatch)*
- **Steps:** pre-request creates a booking with checkin X → `GET /booking?firstname=<name>&checkin=X` (NE-09).
- **Actual:** `[]` – the booking isn't returned.
- **Expected:** docs: "Return bookings that have a checkin date greater than or equal to the set checkin date".
- **Severity Medium**, **Priority P3:** reports/searches by arrival date miss that day's arrivals.
- **Evidence:** `evidence/api/NE-run-3.png`.

### BUG-10 – Failed login returns 200 OK  *(API / auth)*
- **Steps:** `POST /auth` with wrong password (AU-01) or empty body (AU-02).
- **Actual:** 200 OK with `{"reason":"Bad credentials"}`.
- **Expected:** 401 (400 for an empty body). Clients checking the status code treat a failed login as success.
- **Severity Medium**, **Priority P3.** Related: deleting a booking that doesn't exist returns 405 instead of 404 (AU-07).
- **Evidence:** `evidence/api/AU-01-request.png`, `AU-01-response.png`, `AU-run.png`, `AU-run-2.png`.

### BUG-11 – Booking errors don't say which field is wrong  *(UX)*
- **Steps:** reservation page → enter Firstname `T`, Lastname `Q`, Email `not-an-email`, Phone `123` → Reserve Now.
- **Actual:** one red box: "size must be between 11 and 21", "must be a well-formed email address", "size must be between 3 and 18", "size must be between 3 and 30" – no field names, not in form order, fields not highlighted.
- **Expected:** message under each field, e.g. "Phone must be 11–21 digits".
- **Severity Medium**, **Priority P3:** guests can't fix the form easily and may give up.
- **Evidence:** `evidence/exploratory/WS-04-ui-validation.png`.

### BUG-12 – Same vague 409 for every booking failure  *(API – website)*
- **Actual:** checkout-before-checkin and an overlapping booking both return `409 {"error":"Failed to create booking"}`.
- **Expected:** 400 with the reason for bad dates; 409 with "dates not available" for an overlap.
- **Severity Low**, **Priority P3.** **Evidence:** `evidence/api/WS-04a.png`, `WS-04c-3-conflict.png`.

### BUG-13 – New room stores placeholder description and untrimmed number  *(Data)*
- **Actual:** room 909 created in admin comes back from the API as `"roomName": " 909"`, `"description": "Please enter a description for this room"`.
- **Expected:** trimmed room number; no placeholder text saved as real data (guests would see it).
- **Severity Low**, **Priority P3.** **Evidence:** `evidence/exploratory/S1-06b-public-api-rooms.png`.

### BUG-14 – Logout button shown on the login page  *(UI)*
- **Steps:** open `/admin` while logged out (or log out).
- **Actual:** header shows "Logout" next to "Front Page".
- **Expected:** no Logout when nobody is logged in.
- **Severity Low**, **Priority P4.** **Evidence:** `evidence/exploratory/S1-01-login-wrong.png`, `S1-09-logout-direct-url.png`.

### BUG-15 – Homepage calls `room` and `branding` twice  *(Performance)*
- **Actual:** one page load makes two identical `room` and two `branding` requests (DevTools, Fetch/XHR).
- **Expected:** one each. Doubles server load and slows the first render.
- **Severity Low**, **Priority P4.** **Evidence:** `evidence/api/WS-01-devtools.png`.

---

## Part 7 – Test strategy and improvements

### Test split (pyramid)

```
            /\        Manual exploratory – new features, calendar/date UX, admin↔public, a11y  (~10%)
           /  \       UI end-to-end – the 8 "automate first" journeys (book, admin login, room sync) (~15%)
          /----\      API – booking rules, auth, availability, contract vs docs, website API        (~35%)
         /------\     Unit – date/night maths, price summary, field validation, overlap check       (~40%)
```

- **Unit (most):** the bugs I found are rules – nights between dates, price total, valid dates, overlap. These are fast and cheap to test exhaustively at unit level.
- **API:** the API is where bad data gets in (anyone can POST a booking). Every UI rule must be re-checked at API level, plus auth and status codes.
- **UI e2e (few):** only the journeys that make money or break trust – booking, admin login, admin change reaching the public site, contact reaching the inbox. They're slow and break on layout changes, so keep them few with stable locators (labels/roles, test ids).
- **Exploratory:** calendar/date UX and cross-area effects (admin ↔ public) are where the surprising bugs were; scripted tests didn't find the extra-night bug, exploring did.

### Smoke suite (every deploy, < 5 min)
API ping; POST /auth returns token; create + read + delete a booking; home page shows rooms; reservation page loads calendar; admin login works; contact form returns 200.

### Regression suite (every release / nightly)
Postman folders 1–3 (Newman in CI), the 35 test cases (8 automated in Playwright, rest manual each release), and the SQL audit queries from `sql/queries.sql` run against a copy of production data.

### Release checklist
- [ ] Smoke green on the release build
- [ ] No open P0/P1 bugs; P2s agreed with PO
- [ ] Regression run, failures triaged (bug vs flaky vs data)
- [ ] Data audit queries return 0 rows (no overlaps, orphans, duplicate charges)
- [ ] Docs updated for any API change
- [ ] Quick check on mobile width + keyboard-only booking
- [ ] Rollback plan known

### Test data and flaky tests in a shared, resetting environment
- **What I actually saw:** the website reset its data roughly every 10–20 minutes – bookings disappeared, ids restarted (9 then 5) and the admin session ended. A test that creates data in one step and checks it minutes later can fail for no product reason, and can also *pass* for the wrong reason (my 201 that looked like a double booking).
- **Every test makes its own data** (pre-request creates the booking it needs) and never uses a fixed id. Create and check within the same few seconds; if an id goes backwards, mark the run "environment reset", not pass/fail.
- **Unique values** – timestamp in names, dates far in the future so other testers' bookings don't clash.
- **Clean up** – delete what the test created (the chained flow ends with DELETE).
- **Fresh token per folder** – tokens expire/reset within minutes.
- **Generous time limits** and one retry only for the first call (cold start), not for assertions.
- **Flaky = quarantined, not ignored:** move to a quarantine tag, log the run id, fix within a sprint. Track flaky rate per test.
- Keep request volume low; no parallel runs against the shared environment.

### 3 quality measures to track first
1. **Data integrity violations** (rows returned by the audit queries: overlaps, orphans, double charges) – directly measures the worst risk.
2. **Booking failure rate** – % of POST /booking returning 4xx/5xx per day, split by reason. Shows confusing validation (UX) and server errors.
3. **Escaped defects** – bugs found in production per release, by area. Tells us where tests are missing.

### 5 improvements (highest priority first)

| # | Problem | Change | Effort vs value |
|---|---|---|---|
| 1 | API accepts overlapping, backwards, impossible dates and bad prices | Validate on the server + DB constraints (exclusion constraint for overlaps, CHECK checkout > checkin, NOT NULL price) | Medium effort / very high value |
| 2 | Guest unsure which day is checkout; extra night booked | Label check-in and check-out on the calendar, show "3 nights, leaving Fri 15 Jan" before Reserve | Low–medium / high |
| 3 | Error messages don't name the field | Map server errors to fields, show under each input | Low / medium |
| 4 | Data problems found only by chance | Run the SQL audit nightly and alert if any query returns rows | Low / high |
| 5 | Docs and API disagree (filters, types, error codes) | Contract tests generated from the docs in CI; fix docs or code | Low–medium / medium |

-- Jishan Shiledar
--
-- Assumptions I made:
--  * a booking uses the nights from checkin up to (not including) checkout,
--    so checkout day is free for the next guest
--  * cancelled bookings don't block a room
--  * status is compared with lower() because one row has 'Confirmed' (see A06)
-- Screenshots of the outputs are in evidence/sql/, named by query id.


------------------------------------------------------------
-- 1. Required queries
------------------------------------------------------------

-- Q1: each room with count of confirmed bookings + total booked value, 0 if none
select r.id as room_id, r.room_number, r.room_type,
       count(b.id) as confirmed_bookings,
       coalesce(sum(b.totalprice), 0) as total_value
from rooms r
left join bookings b on b.room_id = r.id and lower(b.status) = 'confirmed'
group by r.id, r.room_number, r.room_type
order by r.id;


-- Q2: guests who have more than one booking
select g.id, g.firstname, g.lastname, g.email, count(*) as bookings
from guests g
join bookings b on b.guest_id = g.id
group by g.id, g.firstname, g.lastname, g.email
having count(*) > 1
order by bookings desc, g.id;

-- Q2 again but grouped on email (lowercase). guest 1 and 4 are the same Rahul Verma,
-- so he actually has 3 bookings not 2
select lower(g.email) as email, array_agg(distinct g.id) as guest_ids, count(*) as bookings
from guests g
join bookings b on b.guest_id = g.id
group by lower(g.email)
having count(*) > 1;


-- Q3: rooms free on the nights of 12 and 13 march (guest leaves morning of 14th)
-- overlap rule: existing checkin < our checkout and existing checkout > our checkin
select r.id, r.room_number, r.room_type, r.price_per_night
from rooms r
where not exists (
    select 1 from bookings b
    where b.room_id = r.id
      and lower(b.status) <> 'cancelled'
      and b.checkin < '2026-03-14'
      and b.checkout > '2026-03-12'
)
order by r.id;
-- note: rooms 5 and 7 come back as free but one has no price and one has price 0 (A20)


-- Q4: nights booked per room in march 2026
-- clip each booking to 1 mar - 1 apr and count nights. greatest(0, ..) so the bad
-- booking 3 (checkout before checkin) doesn't give minus nights.
-- the case is needed - first version gave 31 nights for rooms with no bookings
-- because least()/greatest() skip nulls in postgres
select r.id, r.room_number,
       coalesce(sum(case when b.id is null then 0
                    else greatest(0, least(b.checkout, date '2026-04-01')
                                   - greatest(b.checkin, date '2026-03-01'))
                    end), 0) as march_nights
from rooms r
left join bookings b on b.room_id = r.id and lower(b.status) <> 'cancelled'
group by r.id, r.room_number
order by r.id;


------------------------------------------------------------
-- 2. Data audit
-- for each one: what the query found, what bug in the app could cause it,
-- and what constraint would have stopped it
------------------------------------------------------------

-- A01 checkout before checkin
select id, room_id, checkin, checkout, checkout - checkin as nights
from bookings
where checkout < checkin;
-- found: booking 3, 5 mar -> 3 mar (-2 nights)
-- cause: dates only checked for format not order, or fields swapped somewhere
-- fix:   check (checkout > checkin)


-- A02 zero night booking but still charged
select id, room_id, checkin, checkout, totalprice
from bookings
where checkout = checkin;
-- found: booking 4, 20 mar -> 20 mar, totalprice 3800
-- cause: validation uses >= instead of >, price taken from request
-- fix:   same check as A01


-- A03 double booking - same room, overlapping dates, both not cancelled
select a.room_id, a.id as booking1, a.checkin, a.checkout,
       b.id as booking2, b.checkin, b.checkout
from bookings a
join bookings b on a.room_id = b.room_id and a.id < b.id
where lower(a.status) <> 'cancelled'
  and lower(b.status) <> 'cancelled'
  and a.checkin < b.checkout
  and b.checkin < a.checkout;
-- found: room 1 - booking 1 (10-14 mar) and booking 2 (12-15 mar) clash on 12th and 13th
-- cause: availability check and insert not in one transaction (two people booking at the
--        same time), or overlap only checked on the frontend
-- fix:   exclusion constraint
--        create extension btree_gist;
--        alter table bookings add constraint no_overlap
--          exclude using gist (room_id with =, daterange(checkin, checkout) with &&)
--          where (status <> 'cancelled');


-- A04 booking for a room that doesn't exist
select b.id, b.room_id
from bookings b
left join rooms r on r.id = b.room_id
where r.id is null;
-- found: booking 6 -> room 9
-- cause: room deleted while it still had bookings, or room id from request not checked
-- fix:   foreign key bookings.room_id -> rooms.id


-- A05 booking for a guest that doesn't exist
select b.id, b.guest_id
from bookings b
left join guests g on g.id = b.guest_id
where g.id is null;
-- found: booking 7 -> guest 42
-- cause: guest deleted, or guest insert failed but booking still saved (no transaction)
-- fix:   foreign key bookings.guest_id -> guests.id


-- A06 status values
select status, count(*) from bookings group by status;
-- found: 'Confirmed' (booking 8) next to 'confirmed' (9) and 'cancelled' (1)
-- why it matters: any report doing status = 'confirmed' misses booking 8 (21000)
-- cause: status saved as free text from some other screen/import
-- fix:   check (status in ('confirmed','cancelled')) or an enum


-- A07 total price doesn't match nights x room price
select b.id, b.room_id, r.price_per_night,
       b.checkout - b.checkin as nights,
       (b.checkout - b.checkin) * r.price_per_night as should_be,
       b.totalprice
from bookings b
join rooms r on r.id = b.room_id
where b.totalprice is distinct from (b.checkout - b.checkin) * r.price_per_night;
-- found: booking 3 (negative nights), booking 4 (0 nights, 3800),
--        booking 8 (3 nights x 6500 = 19500 but saved as 21000)
-- cause: totalprice comes from the client instead of being calculated on the server
-- fix:   calculate it on the server / trigger, plus check (totalprice > 0)


-- A08 booking made after the stay had already started
select id, checkin, checkout, created_at, status
from bookings
where created_at::date > checkin;
-- found: booking 5 - checkin 10 feb, created 20 feb, still 'confirmed'
-- cause: no rule that checkin must be today or later, or created_at gets overwritten on edit
-- fix:   trigger on insert (a check constraint can't use now())


-- A09 booking created before the guest existed
select b.id as booking_id, b.created_at, g.id as guest_id, g.created_at as guest_created
from bookings b
join guests g on g.id = b.guest_id
where b.created_at::date < g.created_at;
-- found: booking 9 created 22 feb, guest 8 created 25 feb
-- cause: guest created_at overwritten on update, or guest recreated
-- fix:   created_at default now() and not updatable (trigger)


-- A10 same booking charged twice
select booking_id, count(*) as charges, sum(amount) as total, array_agg(id) as payment_ids
from payments
where kind = 'charge' and status = 'captured'
group by booking_id
having count(*) > 1;
-- found: booking 2 - payments 2 and 3, 7500 each, same minute. guest paid 15000
-- cause: double click / retry on pay with no idempotency key
-- fix:   create unique index on payments(booking_id) where kind = 'charge' and status = 'captured'


-- A11 amount captured doesn't match booking total
select p.booking_id, b.totalprice, sum(p.amount) as captured
from payments p
join bookings b on b.id = p.booking_id
where p.status = 'captured'
group by p.booking_id, b.totalprice
having sum(p.amount) <> b.totalprice;
-- found: booking 2 (7500 vs 15000), booking 8 (21000 vs 25000)
-- cause: amount comes from the client, plus the duplicate charge in A10
-- fix:   take amount from bookings.totalprice on the server, daily reconciliation check


-- A12 payment for a booking that doesn't exist
select p.*
from payments p
left join bookings b on b.id = p.booking_id
where b.id is null;
-- found: payment 7, booking 15, 4000 captured - money taken with no booking
-- cause: booking deleted after payment, or booking insert rolled back after payment was saved
-- fix:   foreign key payments.booking_id -> bookings.id


-- A13 paid before the booking was created
select p.id, p.paid_at, b.id as booking_id, b.created_at
from payments p
join bookings b on b.id = p.booking_id
where p.paid_at < b.created_at;
-- found: payment 9 at 08:40, booking 6 created 08:45
-- cause: two services with different clocks / timezones
-- fix:   timestamptz everywhere, one clock source


-- A14 depositpaid = true but no captured payment
select b.id, b.depositpaid, coalesce(string_agg(p.status, ','), 'none') as payments
from bookings b
left join payments p on p.booking_id = b.id
where b.depositpaid = true
group by b.id, b.depositpaid
having count(p.id) filter (where p.status = 'captured') = 0;
-- found: booking 7 (no payment at all), booking 11 (only a failed payment)
-- cause: flag set before the payment result comes back and never reset on failure
-- fix:   don't store it, work it out from payments (view), or only set it from the payment callback


-- A15 cancelled but still charged, no refund
select b.id, b.status, p.id as payment_id, p.amount, p.status
from bookings b
join payments p on p.booking_id = b.id
where lower(b.status) = 'cancelled'
  and p.status = 'captured'
  and not exists (select 1 from payments r where r.booking_id = b.id and r.kind = 'refund');
-- found: booking 9, 7600 captured, no refund. guest 8 also sent a 'Cancellation' message
-- cause: cancel updates the status but never starts a refund
-- fix:   cancel + refund in the same flow, reconciliation report


-- A16 duplicate guests (email different only in case)
select lower(email), array_agg(id), count(*)
from guests
group by lower(email)
having count(*) > 1;
-- found: guest 1 and 4, Rahul Verma, same phone too
-- cause: unique check on email is case sensitive
-- fix:   create unique index on guests (lower(email))


-- A17 invalid email
select id, email
from guests
where email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
-- found: guest 5, fatima.khanexample.com (no @)
-- cause: no email validation on the server
-- fix:   check constraint with the same regex


-- A18 missing phone
select id, firstname, lastname, phone
from guests
where phone is null or phone = '';
-- found: guest 3
-- cause: phone is required on the website form, so this came in some other way (api/admin?)
-- fix:   not null, if phone is really required - need to ask the PO


-- A19 message sent before the guest existed
select m.id, m.created_at, g.id as guest_id, g.created_at as guest_created
from messages m
join guests g on g.id = m.guest_id
where m.created_at::date < g.created_at;
-- found: message 4 (22 feb) from guest 8 (created 25 feb) - same thing as A09


-- A20 room with no price or price 0
select id, room_number, room_type, price_per_night
from rooms
where price_per_night is null or price_per_night <= 0;
-- found: room 5 (null), room 7 (0) - both show as available in Q3
-- cause: admin room form allows empty / 0 price
-- fix:   not null + check (price_per_night > 0)


-- A21 same room number used twice
select room_number, array_agg(id), array_agg(room_type)
from rooms
group by room_number
having count(*) > 1;
-- found: '101' is room 1 (Single) and room 6 (Double)
-- cause: no unique check when admin creates a room
-- fix:   unique (room_number)


-- A22 message from a guest that doesn't exist
select m.*
from messages m
left join guests g on g.id = m.guest_id
where g.id is null;
-- found: message 3, guest 99, 'Refund request', unread. owner can't reply to it
-- fix:   foreign key messages.guest_id -> guests.id


-- quick count of the main checks, used this for the summary table in the report
select 'A01 checkout before checkin' as chk, count(*) from bookings where checkout < checkin
union all select 'A02 zero nights', count(*) from bookings where checkout = checkin
union all select 'A04 missing room', count(*) from bookings b left join rooms r on r.id = b.room_id where r.id is null
union all select 'A05 missing guest', count(*) from bookings b left join guests g on g.id = b.guest_id where g.id is null
union all select 'A06 bad status', count(*) from bookings where status not in ('confirmed','cancelled')
union all select 'A12 payment no booking', count(*) from payments p left join bookings b on b.id = p.booking_id where b.id is null
union all select 'A17 bad email', count(*) from guests where email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
union all select 'A20 no/zero price', count(*) from rooms where price_per_night is null or price_per_night <= 0
union all select 'A22 message no guest', count(*) from messages m left join guests g on g.id = m.guest_id where g.id is null;


------------------------------------------------------------
-- 3. Data -> API
-- can restful-booker create the same problems? (requests/responses in evidence/api/)
------------------------------------------------------------
-- A01 checkout before checkin -> restful-booker POST /booking (request NE-02)
--   body: checkin "2027-03-05", checkout "2027-03-03"
--   result: 200 OK, booking saved with the dates backwards. the API creates the same problem.
--   evidence: evidence/api/NE-run-1.png
--
-- A07 / A20 price not right -> POST /booking with "totalprice": "abc" (NE-05) and -500 (NE-03)
--   result: both 200 OK. "abc" is saved as totalprice null, -500 saved as is.
--   evidence: evidence/api/NE-05-request.png, NE-05-response.png
--
-- bonus: A02 zero nights -> POST /booking with checkin "2027-02-30" (NE-06)
--   result: 200 OK, date silently changed to 2027-03-02 = checkout, so a zero night booking
--   evidence: evidence/api/NE-06-request.png, NE-06-response.png


------------------------------------------------------------
-- 4. Bug report - most serious data problem (full version in the report)
------------------------------------------------------------
-- Title:    Room 101 (room id 1) double booked for 12-13 march
-- Type:     data
-- Severity: critical - two confirmed guests for the same room and nights, one of them
--           turns up and has no room
-- Priority: P1 - arrival is 12 march, 11 days from "now". and nothing stops it
--           happening again on other rooms
-- Steps:    run setup.sql, then query A03
-- Actual:   room_id | booking1 | checkin    | checkout   | booking2 | checkin    | checkout
--           1       | 1        | 2026-03-10 | 2026-03-14 | 2        | 2026-03-12 | 2026-03-15
--           booking 2 was also charged twice (A10)
-- Expected: one active booking per room per night. the website calendar blocks
--           booked dates so the system clearly isn't meant to allow this
-- Evidence: evidence/sql/A03.png
-- Fix:      exclusion constraint from A03 + server side overlap check in a transaction.
--           guest 2 needs to be contacted and moved/refunded

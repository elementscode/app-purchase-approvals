-- demo seed: finance, four departments with heads, eight employees and twenty
-- requests across every status. Every account's password is "demo". Vendors are made up.

insert into users (
  email,
  name,
  role,
  passwordHash
) values
  ('fiona@example.com', 'Fiona Reyes', 'finance', crypt('demo', genSalt('bf', 10))),
  ('priya@example.com', 'Priya Natarajan', 'head', crypt('demo', genSalt('bf', 10))),
  ('diego@example.com', 'Diego Alvarez', 'head', crypt('demo', genSalt('bf', 10))),
  ('grace@example.com', 'Grace Kim', 'head', crypt('demo', genSalt('bf', 10))),
  ('owen@example.com', 'Owen Price', 'head', crypt('demo', genSalt('bf', 10))),
  ('marcus@example.com', 'Marcus Chen', 'employee', crypt('demo', genSalt('bf', 10))),
  ('lena@example.com', 'Lena Vogel', 'employee', crypt('demo', genSalt('bf', 10))),
  ('hannah@example.com', 'Hannah Brooks', 'employee', crypt('demo', genSalt('bf', 10))),
  ('sam@example.com', 'Sam Okafor', 'employee', crypt('demo', genSalt('bf', 10))),
  ('tom@example.com', 'Tom Becker', 'employee', crypt('demo', genSalt('bf', 10))),
  ('aisha@example.com', 'Aisha Rahman', 'employee', crypt('demo', genSalt('bf', 10))),
  ('julia@example.com', 'Julia Moreno', 'employee', crypt('demo', genSalt('bf', 10))),
  ('ravi@example.com', 'Ravi Shah', 'employee', crypt('demo', genSalt('bf', 10)));

insert into departments (
  name,
  quarterlyBudgetCents,
  headId
) values
  ('Engineering', 2500000, (select id from users where email = 'priya@example.com')),
  ('Marketing', 1500000, (select id from users where email = 'diego@example.com')),
  ('Operations', 800000, (select id from users where email = 'grace@example.com')),
  ('Sales', 900000, (select id from users where email = 'owen@example.com'));

update users
set departmentId = d.id
from departments d
where
  (d.name = 'Engineering' and users.email in ('priya@example.com', 'marcus@example.com', 'lena@example.com'))
  or (d.name = 'Marketing' and users.email in ('diego@example.com', 'hannah@example.com', 'sam@example.com'))
  or (d.name = 'Operations' and users.email in ('grace@example.com', 'tom@example.com', 'aisha@example.com'))
  or (d.name = 'Sales' and users.email in ('owen@example.com', 'julia@example.com', 'ravi@example.com'));

-- Walks one request through the same steps the app takes, so its chain and
-- history agree with its status. frac places it in the current quarter (0 is
-- the first day, 1 is now); a negative frac reaches back into last quarter.
-- stopAt names the step a submitted request waits on, or the step that
-- rejected one.
create function seedRequest(
  requesterEmail text,
  itemText text,
  vendorText text,
  dollars numeric,
  categoryText text,
  reasonText text,
  finalStatus text,
  frac numeric,
  stopAt text default null,
  headNote text default '',
  financeNote text default ''
) returns void
language plpgsql
as $$
declare
  requester users%rowtype;
  dept departments%rowtype;
  financeId uuid;
  reqId uuid;
  cents integer := round(dollars * 100);
  qStart timestamptz := date_trunc('quarter', now());
  t0 timestamptz;
  skipHead boolean;
  needsFinance boolean;
  quote text;
begin
  select * into requester from users where email = requesterEmail;
  select * into dept from departments where id = requester.departmentId;
  select id into financeId from users where role = 'finance' limit 1;

  if frac >= 0 then
    t0 := qStart + (now() - qStart) * frac;
  else
    t0 := qStart + interval '90 days' * frac;
  end if;

  quote := 'QUOTE' || chr(10) || vendorText || chr(10) || chr(10)
    || 'Prepared for: ' || requester.name || ', ' || dept.name || chr(10)
    || 'Item: ' || itemText || chr(10)
    || 'Total: $' || to_char(dollars, 'FM999,999,990.00') || chr(10)
    || 'Valid for 30 days.' || chr(10);

  insert into requests (
    requesterId,
    departmentId,
    item,
    vendor,
    amountCents,
    category,
    reason,
    quoteName,
    quoteContentType,
    quoteSize,
    quoteData,
    createdAt
  ) values (
    requester.id,
    dept.id,
    itemText,
    vendorText,
    cents,
    categoryText,
    reasonText,
    'quote-' || lower(regexp_replace(vendorText, '[^A-Za-z0-9]+', '-', 'g')) || '.txt',
    'text/plain',
    octet_length(quote),
    convert_to(quote, 'UTF8'),
    t0
  )
  returning id into reqId;

  insert into requestEvents (requestId, actorId, action, toStatus, createdAt)
  values (reqId, requester.id, 'created', 'draft', t0);

  if finalStatus = 'draft' then
    return;
  end if;

  update requests
  set
    status = 'submitted',
    submittedAt = t0 + interval '20 minutes'
  where id = reqId;

  insert into requestEvents (requestId, actorId, action, fromStatus, toStatus, createdAt)
  values (reqId, requester.id, 'submitted', 'draft', 'submitted', t0 + interval '20 minutes');

  skipHead := dept.headId = requester.id;
  needsFinance := skipHead or cents > 100000;

  insert into approvals (requestId, step, position, status, approverId, comment)
  values (
    reqId,
    'head',
    1,
    case when skipHead then 'skipped' else 'pending' end,
    dept.headId,
    case when skipHead then 'The requester heads this department, so finance approves instead.' else '' end
  );

  if needsFinance then
    insert into approvals (requestId, step, position, status)
    values (reqId, 'finance', 2, case when skipHead then 'pending' else 'waiting' end);
  end if;

  -- The head decides, unless this one waits on the head or skipped it.
  if not skipHead and not (finalStatus = 'submitted' and stopAt = 'head') then
    if finalStatus = 'rejected' and stopAt = 'head' then
      update approvals
      set
        status = 'rejected',
        comment = headNote,
        decidedAt = least(now(), t0 + interval '3 hours')
      where requestId = reqId and step = 'head';

      update approvals set status = 'skipped' where requestId = reqId and status = 'waiting';
      update requests set status = 'rejected' where id = reqId;

      insert into requestEvents (requestId, actorId, action, step, fromStatus, toStatus, comment, createdAt)
      values (reqId, dept.headId, 'rejected', 'head', 'submitted', 'rejected', headNote, least(now(), t0 + interval '3 hours'));

      return;
    end if;

    update approvals
    set
      status = 'approved',
      comment = headNote,
      decidedAt = least(now(), t0 + interval '3 hours')
    where requestId = reqId and step = 'head';

    if needsFinance then
      update approvals set status = 'pending' where requestId = reqId and step = 'finance';

      insert into requestEvents (requestId, actorId, action, step, comment, createdAt)
      values (reqId, dept.headId, 'approved', 'head', headNote, least(now(), t0 + interval '3 hours'));
    else
      update requests set status = 'approved' where id = reqId;

      insert into requestEvents (requestId, actorId, action, step, fromStatus, toStatus, comment, createdAt)
      values (reqId, dept.headId, 'approved', 'head', 'submitted', 'approved', headNote, least(now(), t0 + interval '3 hours'));
    end if;
  end if;

  if needsFinance and finalStatus <> 'submitted' then
    if finalStatus = 'rejected' then
      update approvals
      set
        status = 'rejected',
        approverId = financeId,
        comment = financeNote,
        decidedAt = least(now(), t0 + interval '6 hours')
      where requestId = reqId and step = 'finance';

      update requests set status = 'rejected' where id = reqId;

      insert into requestEvents (requestId, actorId, action, step, fromStatus, toStatus, comment, createdAt)
      values (reqId, financeId, 'rejected', 'finance', 'submitted', 'rejected', financeNote, least(now(), t0 + interval '6 hours'));

      return;
    end if;

    update approvals
    set
      status = 'approved',
      approverId = financeId,
      comment = financeNote,
      decidedAt = least(now(), t0 + interval '6 hours')
    where requestId = reqId and step = 'finance';

    update requests set status = 'approved' where id = reqId;

    insert into requestEvents (requestId, actorId, action, step, fromStatus, toStatus, comment, createdAt)
    values (reqId, financeId, 'approved', 'finance', 'submitted', 'approved', financeNote, least(now(), t0 + interval '6 hours'));
  end if;

  if finalStatus in ('ordered', 'received') then
    update requests set status = 'ordered' where id = reqId;

    insert into requestEvents (requestId, actorId, action, fromStatus, toStatus, createdAt)
    values (reqId, financeId, 'ordered', 'approved', 'ordered', least(now(), t0 + interval '10 hours'));
  end if;

  if finalStatus = 'received' then
    update requests set status = 'received' where id = reqId;

    insert into requestEvents (requestId, actorId, action, fromStatus, toStatus, createdAt)
    values (reqId, requester.id, 'received', 'ordered', 'received', least(now(), t0 + interval '30 hours'));
  end if;
end;
$$;

select seedRequest('marcus@example.com', 'Cloud architecture certification course', 'Cloudpath Academy', 299, 'Training', 'Prep for the infrastructure migration next quarter.', 'received', -0.5);
select seedRequest('aisha@example.com', 'Label printer and supplies', 'Inkline Supply', 389, 'Office supplies', 'The old printer jams on every shipping label.', 'received', 0.04, null, 'Fine, go ahead.');
select seedRequest('sam@example.com', 'Design tool team plan, annual', 'Palette Studio', 600, 'Software', 'Five seats for the content team, replacing per-person plans.', 'received', 0.06, null, 'Approved. Cancel the individual plans after.');
select seedRequest('marcus@example.com', 'Developer laptop, 16-inch', 'Northbay Computers', 3499, 'Hardware', 'Replacement for a 2019 laptop that can no longer run the build locally.', 'ordered', 0.08, null, 'Yes, overdue.', 'Approved. Ordering through our business account.');
select seedRequest('diego@example.com', 'Paid social campaign, October', 'Brightreach Media', 3000, 'Marketing', 'Paid push for the fall launch, targeting operations leaders.', 'ordered', 0.1, null, '', 'Approved against the Q4 marketing plan.');
select seedRequest('julia@example.com', 'Flights to Chicago customer summit', 'Lakeshore Travel', 1120, 'Travel', 'Two attendees for the Midwest customer summit.', 'ordered', 0.12, null, 'Approved, book economy.', 'Booked.');
select seedRequest('hannah@example.com', 'Trade show booth, Ops Leaders Expo', 'Ops Leaders Expo', 8500, 'Marketing', 'Our biggest lead source last year. Includes a 10x10 booth and two passes.', 'approved', 0.18, null, 'Strongly support this one.', 'Approved. Please send the invoice to AP.');
select seedRequest('lena@example.com', 'USB-C docking stations (x4)', 'Portwell Electronics', 596, 'Hardware', 'For the four new hires starting this month.', 'approved', 0.22, null, 'Approved.');
select seedRequest('tom@example.com', 'Ergonomic chairs (x6)', 'Fernhill Furniture', 5400, 'Furniture', 'Replacing the warehouse office chairs flagged in the safety review.', 'approved', 0.26, null, 'These are long overdue.', 'Approved. Safety review item, so it takes priority.');
select seedRequest('ravi@example.com', 'Client dinner, Acme renewal', 'The Grill Room', 480, 'Travel', 'Dinner with the Acme buying committee ahead of the renewal.', 'approved', 0.3, null, 'Approved. Keep the receipt.');
select seedRequest('owen@example.com', 'CRM data cleanup contractor', 'DataTidy LLC', 2250, 'Professional services', 'Dedupe and enrich 40k CRM records before the territory planning.', 'approved', 0.33, null, '', 'Approved for one engagement. Fixed fee, no overage.');
select seedRequest('tom@example.com', 'Standing desk converters (x3)', 'Upright Office Co.', 735, 'Furniture', 'Requested by three people on the dispatch team.', 'rejected', 0.36, 'head', 'We have four spare converters in storage. Grab those first.');
select seedRequest('hannah@example.com', 'Product launch video production', 'Northlight Studio', 6200, 'Professional services', 'A two-minute launch film with motion graphics.', 'rejected', 0.4, 'finance', 'Good idea, it is a big launch.', 'This would put Marketing over budget this quarter. Re-scope to about $4,000 and resubmit.');
select seedRequest('lena@example.com', 'IDE licenses (5 seats)', 'Kodex Tools', 1245, 'Software', 'Annual renewal for the backend team.', 'submitted', 0.5, 'finance', 'Approved, we use these every day.');
select seedRequest('priya@example.com', 'Engineering offsite venue deposit', 'Pinecrest Lodge', 4800, 'Travel', 'Deposit for the two-day planning offsite in November, 14 people.', 'submitted', 0.58, 'finance');
select seedRequest('julia@example.com', 'Call recording seats (4)', 'Callwise', 5760, 'Software', 'Call recording for the four new account executives.', 'submitted', 0.66, 'finance', 'Approved. The new AEs need this to ramp.');
select seedRequest('marcus@example.com', 'Tracing add-on, Q4', 'Tracelight', 2400, 'Software', 'Tracing for the checkout service before the holiday traffic.', 'submitted', 0.74, 'head');
select seedRequest('sam@example.com', 'Branded hoodies for the conference', 'Stitchyard', 940, 'Marketing', 'Fifty hoodies for the booth team and giveaways.', 'submitted', 0.82, 'head');
select seedRequest('aisha@example.com', 'First aid kits and safety signage', 'Harbor Safety Supply', 212, 'Office supplies', 'Restock after the safety audit.', 'draft', 0.88);
select seedRequest('ravi@example.com', 'Negotiation workshop', 'Closewell Training', 1800, 'Training', 'Two-day workshop for the sales team.', 'draft', 0.94);

drop function seedRequest(text, text, text, numeric, text, text, text, numeric, text, text, text);

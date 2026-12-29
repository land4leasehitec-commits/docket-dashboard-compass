create extension if not exists vector with schema extensions;

create type public.app_role as enum ('admin', 'user');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text not null default '',
  created_at timestamptz not null default now()
);

create table public.user_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade not null,
  role public.app_role not null,
  unique (user_id, role)
);

grant select on public.profiles to authenticated;
grant all on public.profiles to service_role;
grant select on public.user_roles to authenticated;
grant all on public.user_roles to service_role;
alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;

create or replace function public.has_role(_user_id uuid, _role public.app_role)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.user_roles where user_id = _user_id and role = _role) $$;
revoke execute on function public.has_role(uuid, public.app_role) from public, anon;
grant execute on function public.has_role(uuid, public.app_role) to authenticated, service_role;

create policy "Read own profile or admin reads all" on public.profiles for select to authenticated
  using (id = (select auth.uid()) or (select public.has_role((select auth.uid()), 'admin')));
create policy "Read own role or admin reads all" on public.user_roles for select to authenticated
  using (user_id = (select auth.uid()) or (select public.has_role((select auth.uid()), 'admin')));

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, email)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''), coalesce(new.email, ''))
  on conflict (id) do nothing;
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.admin_exists()
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.user_roles where role = 'admin') $$;
grant execute on function public.admin_exists() to anon, authenticated, service_role;

-- Cases
create table public.cases (
  id uuid primary key default gen_random_uuid(),
  case_number text not null,
  title text not null,
  court text not null default '',
  case_type text not null default 'Civil',
  status text not null default 'open' check (status in ('open','in_progress','hearing_scheduled','judgment_reserved','disposed','appeal','closed')),
  priority text not null default 'medium' check (priority in ('low','medium','high')),
  client_name text not null default '',
  opposing_party text not null default '',
  advocate text not null default '',
  filing_date date,
  next_hearing_date date,
  description text not null default '',
  ai_summary text,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index cases_status_idx on public.cases (status);
create index cases_next_hearing_idx on public.cases (next_hearing_date);
grant select, insert, update, delete on public.cases to authenticated;
grant all on public.cases to service_role;
alter table public.cases enable row level security;
create policy "Signed-in users read cases" on public.cases for select to authenticated using (true);
create policy "Admins add cases" on public.cases for insert to authenticated with check ((select public.has_role((select auth.uid()), 'admin')));
create policy "Admins edit cases" on public.cases for update to authenticated using ((select public.has_role((select auth.uid()), 'admin'))) with check ((select public.has_role((select auth.uid()), 'admin')));
create policy "Admins delete cases" on public.cases for delete to authenticated using ((select public.has_role((select auth.uid()), 'admin')));

create table public.hearings (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  hearing_date date not null,
  purpose text not null default '',
  outcome text not null default '',
  next_step text not null default '',
  created_at timestamptz not null default now()
);
create index hearings_case_idx on public.hearings (case_id, hearing_date desc);
create index hearings_date_idx on public.hearings (hearing_date);
grant select, insert, update, delete on public.hearings to authenticated;
grant all on public.hearings to service_role;
alter table public.hearings enable row level security;
create policy "Signed-in users read hearings" on public.hearings for select to authenticated using (true);
create policy "Admins add hearings" on public.hearings for insert to authenticated with check ((select public.has_role((select auth.uid()), 'admin')));
create policy "Admins edit hearings" on public.hearings for update to authenticated using ((select public.has_role((select auth.uid()), 'admin'))) with check ((select public.has_role((select auth.uid()), 'admin')));
create policy "Admins delete hearings" on public.hearings for delete to authenticated using ((select public.has_role((select auth.uid()), 'admin')));

-- Documents
create table public.documents (
  id uuid primary key default gen_random_uuid(),
  case_id uuid references public.cases(id) on delete set null,
  file_name text not null,
  storage_path text not null unique,
  language text not null default 'english',
  size_bytes bigint not null default 0,
  source text not null default 'upload' check (source in ('upload','github')),
  github_path text,
  github_sha text,
  github_synced boolean not null default false,
  github_error text,
  status text not null default 'pending' check (status in ('pending','processing','ready','needs_review','failed')),
  error text,
  sender text,
  subject text,
  document_date date,
  summary text,
  parties text[] not null default '{}',
  amounts text[] not null default '{}',
  action_items text[] not null default '{}',
  page_count integer,
  text_chars integer,
  uploaded_by uuid,
  created_at timestamptz not null default now(),
  processed_at timestamptz
);
create index documents_case_idx on public.documents (case_id);
create index documents_created_idx on public.documents (created_at desc);
create index documents_language_idx on public.documents (language);
create unique index documents_github_path_idx on public.documents (github_path) where github_path is not null;
grant select, insert, update, delete on public.documents to authenticated;
grant all on public.documents to service_role;
alter table public.documents enable row level security;
create policy "Signed-in users read documents" on public.documents for select to authenticated using (true);
create policy "Signed-in users upload documents" on public.documents for insert to authenticated
  with check (uploaded_by = (select auth.uid()) and source = 'upload' and status = 'pending');
create policy "Admins edit documents" on public.documents for update to authenticated using ((select public.has_role((select auth.uid()), 'admin'))) with check ((select public.has_role((select auth.uid()), 'admin')));
create policy "Admins delete documents" on public.documents for delete to authenticated using ((select public.has_role((select auth.uid()), 'admin')));

create table public.document_chunks (
  id bigint generated always as identity primary key,
  document_id uuid not null references public.documents(id) on delete cascade,
  chunk_index integer not null,
  content text not null,
  embedding extensions.vector(3072) not null
);
create index document_chunks_document_idx on public.document_chunks (document_id);
grant select on public.document_chunks to authenticated;
grant all on public.document_chunks to service_role;
alter table public.document_chunks enable row level security;
create policy "Signed-in users read passages" on public.document_chunks for select to authenticated using (true);

create or replace function public.match_document_chunks(query_embedding extensions.vector(3072), match_count integer default 8, filter_case uuid default null)
returns table (document_id uuid, file_name text, case_id uuid, chunk_index integer, content text, similarity double precision)
language sql stable security invoker set search_path = public, extensions
as $$
  select c.document_id, d.file_name, d.case_id, c.chunk_index, c.content,
         1 - (c.embedding <=> query_embedding) as similarity
  from public.document_chunks c
  join public.documents d on d.id = c.document_id
  where filter_case is null or d.case_id = filter_case
  order by c.embedding <=> query_embedding
  limit least(greatest(match_count, 1), 20)
$$;
revoke execute on function public.match_document_chunks(extensions.vector, integer, uuid) from public, anon;
grant execute on function public.match_document_chunks(extensions.vector, integer, uuid) to authenticated, service_role;

-- Public dashboard: totals only
create or replace function public.public_dashboard_stats()
returns jsonb language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'total_cases', (select count(*) from cases),
    'active_cases', (select count(*) from cases where status not in ('disposed','closed')),
    'disposed_cases', (select count(*) from cases where status in ('disposed','closed')),
    'upcoming_hearings', (select count(*) from cases where next_hearing_date between current_date and current_date + 30),
    'total_documents', (select count(*) from documents),
    'by_status', coalesce((select jsonb_agg(jsonb_build_object('key', status, 'count', n) order by n desc) from (select status, count(*) n from cases group by status) s), '[]'::jsonb),
    'by_court', coalesce((select jsonb_agg(jsonb_build_object('key', court, 'count', n) order by n desc) from (select court, count(*) n from cases group by court order by count(*) desc limit 8) s), '[]'::jsonb),
    'by_type', coalesce((select jsonb_agg(jsonb_build_object('key', case_type, 'count', n) order by n desc) from (select case_type, count(*) n from cases group by case_type) s), '[]'::jsonb),
    'by_language', coalesce((select jsonb_agg(jsonb_build_object('key', language, 'count', n) order by n desc) from (select language, count(*) n from documents group by language) s), '[]'::jsonb),
    'by_month', coalesce((select jsonb_agg(jsonb_build_object('key', m, 'count', n) order by m) from (select to_char(date_trunc('month', filing_date), 'YYYY-MM') m, count(*) n from cases where filing_date >= date_trunc('month', current_date) - interval '11 months' group by 1) s), '[]'::jsonb)
  )
$$;
grant execute on function public.public_dashboard_stats() to anon, authenticated, service_role;

-- Storage: private pdf bucket
create policy "Signed-in users read pdfs" on storage.objects for select to authenticated using (bucket_id = 'pdf');
create policy "Signed-in users upload pdfs" on storage.objects for insert to authenticated with check (bucket_id = 'pdf' and (storage.foldername(name))[1] = 'incoming');
create policy "Admins delete pdfs" on storage.objects for delete to authenticated using (bucket_id = 'pdf' and (select public.has_role((select auth.uid()), 'admin')));

-- Sample cases
insert into public.cases (id, case_number, title, court, case_type, status, priority, client_name, opposing_party, advocate, filing_date, next_hearing_date, description) values
  ('10000000-0000-0000-0000-000000000001', 'OS 214/2025', 'Lease renewal dispute – Survey No. 88, Madhapur', 'City Civil Court, Hyderabad', 'Civil', 'hearing_scheduled', 'high', 'Sample Client A', 'Sample Lessor B', 'Sample Advocate 1', '2025-03-14', '2027-01-12', 'Sample case. Dispute over renewal terms of a 15-year ground lease.'),
  ('10000000-0000-0000-0000-000000000002', 'WP 4471/2026', 'Challenge to land conversion order', 'High Court for the State of Telangana', 'Writ', 'in_progress', 'high', 'Sample Client A', 'State Revenue Department', 'Sample Advocate 2', '2026-02-03', '2027-01-21', 'Sample case. Writ petition against refusal of non-agricultural conversion.'),
  ('10000000-0000-0000-0000-000000000003', 'OS 902/2024', 'Recovery of lease rent arrears', 'City Civil Court, Hyderabad', 'Civil', 'judgment_reserved', 'medium', 'Sample Client C', 'Sample Tenant D', 'Sample Advocate 1', '2024-08-22', null, 'Sample case. Suit for recovery of arrears with interest.'),
  ('10000000-0000-0000-0000-000000000004', 'ARB 37/2026', 'Arbitration – development agreement termination', 'Arbitral Tribunal, Hyderabad', 'Arbitration', 'open', 'medium', 'Sample Client E', 'Sample Developer F', 'Sample Advocate 3', '2026-06-10', '2027-02-04', 'Sample case. Claim for damages after termination of a joint development agreement.'),
  ('10000000-0000-0000-0000-000000000005', 'LGC 58/2023', 'Land grabbing complaint – Shamshabad parcel', 'Special Court, Ranga Reddy', 'Land', 'disposed', 'low', 'Sample Client C', 'Sample Occupant G', 'Sample Advocate 2', '2023-11-05', null, 'Sample case. Disposed in favour of the client.'),
  ('10000000-0000-0000-0000-000000000006', 'CCCA 119/2026', 'Appeal against partition decree', 'High Court for the State of Telangana', 'Appeal', 'appeal', 'medium', 'Sample Client H', 'Sample Respondent I', 'Sample Advocate 3', '2026-09-18', '2027-01-29', 'Sample case. First appeal against trial court partition decree.'),
  ('10000000-0000-0000-0000-000000000007', 'RC 301/2026', 'Eviction petition – commercial premises', 'Rent Controller, Secunderabad', 'Rent Control', 'hearing_scheduled', 'low', 'Sample Client E', 'Sample Tenant J', 'Sample Advocate 1', '2026-11-02', '2027-01-08', 'Sample case. Eviction on grounds of wilful default.'),
  ('10000000-0000-0000-0000-000000000008', 'OS 77/2026', 'Specific performance of sale agreement', 'District Court, Sangareddy', 'Civil', 'open', 'high', 'Sample Client H', 'Sample Vendor K', 'Sample Advocate 2', '2026-12-01', '2027-02-17', 'Sample case. Suit seeking specific performance of an agreement of sale.');
insert into public.hearings (case_id, hearing_date, purpose, outcome, next_step) values
  ('10000000-0000-0000-0000-000000000001', '2026-11-18', 'Filing of written statement', 'Written statement taken on record', 'Framing of issues'),
  ('10000000-0000-0000-0000-000000000001', '2027-01-12', 'Framing of issues', '', ''),
  ('10000000-0000-0000-0000-000000000002', '2026-12-09', 'Admission', 'Notice issued to respondents', 'Counter affidavit'),
  ('10000000-0000-0000-0000-000000000002', '2027-01-21', 'Counter affidavit', '', ''),
  ('10000000-0000-0000-0000-000000000003', '2026-12-15', 'Final arguments', 'Arguments concluded, judgment reserved', 'Await judgment'),
  ('10000000-0000-0000-0000-000000000007', '2027-01-08', 'Evidence of petitioner', '', '');
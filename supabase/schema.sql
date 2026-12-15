-- Beans & Bites — Complete Supabase PostgreSQL + Auth + Storage Setup
-- Paste this entire file into Supabase Dashboard -> SQL Editor -> New Query -> Run

-- 1. PROFILES TABLE (extends auth.users)
create table if not exists public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    username text not null default '',
    full_name text not null default '',
    email text not null default '',
    phone_number text not null default '',
    is_phone_verified boolean not null default false,
    date_of_birth text not null default '',
    location text not null default '',
    gender text not null default 'Prefer not to say',
    level integer not null default 1,
    bio text not null default '',
    favorite_brew_method text not null default 'Pour Over',
    avatar_url text,
    updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "Profiles are viewable by signed-in users" on public.profiles;
create policy "Profiles are viewable by signed-in users"
    on public.profiles for select
    to authenticated
    using (true);

drop policy if exists "Users can insert own profile" on public.profiles;
create policy "Users can insert own profile"
    on public.profiles for insert
    to authenticated
    with check (auth.uid() = id);

drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile"
    on public.profiles for update
    to authenticated
    using (auth.uid() = id)
    with check (auth.uid() = id);

-- Trigger to auto-create profile when a user signs up via Supabase Auth
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
    insert into public.profiles (id, email, full_name, username)
    values (
        new.id,
        coalesce(new.email, ''),
        coalesce(new.raw_user_meta_data->>'full_name', split_part(coalesce(new.email, 'barista'), '@', 1)),
        coalesce(new.raw_user_meta_data->>'username', split_part(coalesce(new.email, 'barista'), '@', 1))
    )
    on conflict (id) do nothing;
    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute procedure public.handle_new_user();

-- 2. COFFEE BEANS CELLAR TABLE
create table if not exists public.coffee_beans (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    name text not null,
    roaster text not null default '',
    origin text not null default '',
    elevation_meters integer,
    process_raw text not null default 'Washed',
    roast_level_raw text not null default 'Medium',
    flavor_notes jsonb not null default '[]'::jsonb,
    roast_date timestamptz not null default now(),
    remaining_grams double precision not null default 250.0,
    is_favorite boolean not null default false,
    added_at timestamptz not null default now()
);

create index if not exists idx_coffee_beans_user on public.coffee_beans(user_id, added_at desc);

alter table public.coffee_beans enable row level security;

drop policy if exists "Users manage own coffee beans" on public.coffee_beans;
create policy "Users manage own coffee beans"
    on public.coffee_beans for all
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

-- 3. BREW SESSIONS & SENSORY RADAR LOGS TABLE
create table if not exists public.brew_sessions (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    ritual_id uuid,
    ritual_title text not null,
    method_raw text not null,
    roast_raw text not null default 'Medium',
    brew_temp_c double precision not null default 93,
    duration_seconds integer not null default 180,
    brewed_at timestamptz not null default now(),
    rating integer not null default 5,
    dose_grams double precision not null default 18.0,
    water_ml integer not null default 280,
    grind_size_raw text not null default 'Medium',
    acidity double precision not null default 0.5,
    sweetness double precision not null default 0.5,
    bitterness double precision not null default 0.3,
    body double precision not null default 0.5,
    flavor_notes text not null default '',
    notes text not null default ''
);

create index if not exists idx_brew_sessions_user on public.brew_sessions(user_id, brewed_at desc);

alter table public.brew_sessions enable row level security;

drop policy if exists "Users manage own brew sessions" on public.brew_sessions;
create policy "Users manage own brew sessions"
    on public.brew_sessions for all
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

-- 4. SAVED RECIPES (BOOKMARKS) TABLE
create table if not exists public.saved_rituals (
    user_id uuid not null references auth.users(id) on delete cascade,
    ritual_id uuid not null,
    saved_at timestamptz not null default now(),
    primary key (user_id, ritual_id)
);

alter table public.saved_rituals enable row level security;

drop policy if exists "Users manage own saved rituals" on public.saved_rituals;
create policy "Users manage own saved rituals"
    on public.saved_rituals for all
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

-- 5. COMMUNITY POSTS & CUSTOM RECIPES TABLE
create table if not exists public.community_posts (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    author_username text not null default '',
    author_name text not null,
    author_avatar text not null default 'avatar_alex',
    author_level integer not null default 1,
    ritual_id uuid not null,
    ritual_title text not null,
    bean_name text not null default 'House Blend',
    method_raw text not null,
    roast_raw text not null default 'Medium',
    description text not null default '',
    pairings text not null default '',
    dose_grams double precision not null default 18.0,
    water_ml integer not null default 280,
    brew_temp integer not null default 93,
    brew_time_seconds integer not null default 180,
    flavor_notes jsonb not null default '[]'::jsonb,
    hashtags jsonb not null default '[]'::jsonb,
    steps_json jsonb not null default '[]'::jsonb,
    image_name text not null default 'ritual_placeholder',
    image_url text,
    likes_count integer not null default 0,
    created_at timestamptz not null default now()
);

create index if not exists idx_community_posts_created on public.community_posts(created_at desc);

alter table public.community_posts enable row level security;

drop policy if exists "Community posts are readable by signed-in users" on public.community_posts;
create policy "Community posts are readable by signed-in users"
    on public.community_posts for select
    to authenticated
    using (true);

drop policy if exists "Users can insert own community posts" on public.community_posts;
create policy "Users can insert own community posts"
    on public.community_posts for insert
    to authenticated
    with check (auth.uid() = user_id);

drop policy if exists "Signed-in users can update community post likes or own post" on public.community_posts;
create policy "Signed-in users can update community post likes or own post"
    on public.community_posts for update
    to authenticated
    using (true);

drop policy if exists "Users can delete own community posts" on public.community_posts;
create policy "Users can delete own community posts"
    on public.community_posts for delete
    to authenticated
    using (auth.uid() = user_id);

-- 6. SUPABASE STORAGE BUCKET FOR CUSTOM RECIPE & PROFILE PHOTOS
insert into storage.buckets (id, name, public)
values ('coffee-media', 'coffee-media', true)
on conflict (id) do nothing;

-- Public buckets serve direct object URLs automatically without a broad SELECT policy.
-- Scope SELECT/INSERT/UPDATE/DELETE strictly to the authenticated user's own folder so clients cannot list other users' files.
drop policy if exists "Public read access for coffee-media" on storage.objects;

drop policy if exists "Users read own files in coffee-media" on storage.objects;
create policy "Users read own files in coffee-media"
    on storage.objects for select
    to authenticated
    using (bucket_id = 'coffee-media' and auth.uid()::text = (storage.foldername(name))[1]);

drop policy if exists "Authenticated users upload to coffee-media" on storage.objects;
create policy "Authenticated users upload to coffee-media"
    on storage.objects for insert
    to authenticated
    with check (bucket_id = 'coffee-media' and auth.uid()::text = (storage.foldername(name))[1]);

drop policy if exists "Users update own files in coffee-media" on storage.objects;
create policy "Users update own files in coffee-media"
    on storage.objects for update
    to authenticated
    using (bucket_id = 'coffee-media' and auth.uid()::text = (storage.foldername(name))[1]);

drop policy if exists "Users delete own files in coffee-media" on storage.objects;
create policy "Users delete own files in coffee-media"
    on storage.objects for delete
    to authenticated
    using (bucket_id = 'coffee-media' and auth.uid()::text = (storage.foldername(name))[1]);

-- 7. COMMUNITY CHANNELS & REAL-TIME CHAT MESSAGES
create table if not exists public.community_channels (
    id uuid primary key,
    user_id uuid references auth.users(id) on delete set null,
    title text not null,
    description text not null default '',
    icon text not null default 'cup.and.saucer.fill',
    kind text not null default 'community',
    is_private boolean not null default false,
    active_now integer not null default 1,
    total_members integer not null default 1,
    created_at timestamptz not null default now()
);

alter table public.community_channels enable row level security;

drop policy if exists "Community channels are viewable by signed-in users" on public.community_channels;
create policy "Community channels are viewable by signed-in users"
    on public.community_channels for select
    to authenticated
    using (true);

drop policy if exists "Signed-in users can create community channels" on public.community_channels;
create policy "Signed-in users can create community channels"
    on public.community_channels for insert
    to authenticated
    with check (auth.uid() = user_id);

create table if not exists public.community_messages (
    id uuid primary key,
    room_id uuid not null references public.community_channels(id) on delete cascade,
    user_id uuid references auth.users(id) on delete set null,
    author_username text not null,
    text text not null,
    ritual_id uuid,
    ritual_title text,
    is_pinned boolean not null default false,
    created_at timestamptz not null default now()
);

create index if not exists idx_community_messages_room on public.community_messages(room_id, created_at asc);

alter table public.community_messages enable row level security;

drop policy if exists "Community messages are readable by signed-in users" on public.community_messages;
create policy "Community messages are readable by signed-in users"
    on public.community_messages for select
    to authenticated
    using (true);

drop policy if exists "Signed-in users can send community messages" on public.community_messages;
create policy "Signed-in users can send community messages"
    on public.community_messages for insert
    to authenticated
    with check (auth.uid() = user_id);

-- Seed 3 clean default community channels with deterministic UUIDs
insert into public.community_channels (id, title, description, icon, kind, active_now, total_members)
values
    ('11111111-1111-4111-8111-111111111101', 'Daily Extraction Chat', 'Your everyday morning coffee check-in and brew tweaks.', 'cup.and.saucer.fill', 'official', 1, 1),
    ('11111111-1111-4111-8111-111111111102', 'Origin & Terroir', 'Geishas, Indian estates, and farm discussions.', 'globe.americas.fill', 'official', 1, 1),
    ('11111111-1111-4111-8111-111111111103', 'Artisanal Food Pairings', 'Coffee harmonies with pastries, chocolate, and Indian snacks.', 'fork.knife', 'community', 1, 1)
on conflict (id) do update
set active_now = excluded.active_now,
    total_members = excluded.total_members;

-- Enable Supabase Realtime broadcasts for live multi-user chat
do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'community_channels'
    ) then
        alter publication supabase_realtime add table public.community_channels;
    end if;

    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'community_messages'
    ) then
        alter publication supabase_realtime add table public.community_messages;
    end if;
end $$;

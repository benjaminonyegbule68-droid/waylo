-- ============================================================
-- WAYLO
-- INITIAL DATABASE SCHEMA
-- Migration: 001_initial_schema.sql
-- Database: Supabase PostgreSQL
-- ============================================================

begin;

-- ============================================================
-- 1. EXTENSIONS
-- ============================================================

create extension if not exists pgcrypto;


-- ============================================================
-- 2. ENUM TYPES
-- ============================================================

create type public.account_role as enum (
    'passenger',
    'driver',
    'admin'
);

create type public.driver_application_status as enum (
    'pending',
    'under_review',
    'approved',
    'rejected',
    'suspended'
);

create type public.driver_availability as enum (
    'offline',
    'available',
    'busy'
);

create type public.ride_status as enum (
    'requested',
    'searching',
    'accepted',
    'driver_arriving',
    'arrived',
    'in_progress',
    'completed',
    'cancelled',
    'no_driver_found'
);

create type public.vehicle_category as enum (
    'standard',
    'comfort',
    'campus'
);

create type public.payment_status as enum (
    'pending',
    'processing',
    'successful',
    'failed',
    'refunded'
);

create type public.payment_method as enum (
    'cash',
    'card',
    'transfer',
    'wallet'
);


-- ============================================================
-- 3. COMMON UPDATED_AT FUNCTION
-- ============================================================

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin

    new.updated_at = now();

    return new;

end;
$$;


-- ============================================================
-- 4. PROFILES
-- ============================================================

create table public.profiles (

    id uuid primary key
        references auth.users(id)
        on delete cascade,

    role public.account_role
        not null default 'passenger',

    first_name text
        not null default '',

    last_name text
        not null default '',

    phone text,

    avatar_url text,

    is_active boolean
        not null default true,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 5. AUTOMATIC PROFILE CREATION
-- ============================================================

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin

    insert into public.profiles (

        id,
        role,
        first_name,
        last_name,
        phone

    )

    values (

        new.id,

        'passenger',

        coalesce(
            new.raw_user_meta_data ->> 'first_name',
            ''
        ),

        coalesce(
            new.raw_user_meta_data ->> 'last_name',
            ''
        ),

        nullif(
            new.raw_user_meta_data ->> 'phone',
            ''
        )

    )

    on conflict (id) do nothing;

    return new;

end;
$$;


create trigger on_auth_user_created

after insert on auth.users

for each row

execute function public.handle_new_user();


-- ============================================================
-- 6. ADMIN CHECK FUNCTION
-- ============================================================

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$

    select exists (

        select 1

        from public.profiles

        where id = (select auth.uid())

        and role = 'admin'

        and is_active = true

    );

$$;


-- ============================================================
-- 7. DRIVER APPLICATIONS
-- ============================================================

create table public.driver_applications (

    id uuid primary key default gen_random_uuid(),

    user_id uuid not null
        references public.profiles(id)
        on delete cascade,

    application_status
        public.driver_application_status
        not null default 'pending',

    full_name text not null,

    phone text not null,

    residential_address text,

    city text,

    state text,

    driving_experience_years integer
        check (
            driving_experience_years is null
            or driving_experience_years >= 0
        ),

    licence_storage_path text,

    identification_storage_path text,

    additional_information text,

    reviewed_by uuid
        references public.profiles(id),

    reviewed_at timestamptz,

    rejection_reason text,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 8. APPROVED DRIVER PROFILES
-- ============================================================

create table public.driver_profiles (

    user_id uuid primary key
        references public.profiles(id)
        on delete cascade,

    application_id uuid unique
        references public.driver_applications(id),

    availability public.driver_availability
        not null default 'offline',

    is_verified boolean
        not null default false,

    rating numeric(3,2)
        not null default 0
        check (rating between 0 and 5),

    completed_rides integer
        not null default 0
        check (completed_rides >= 0),

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 9. VEHICLES
-- ============================================================

create table public.vehicles (

    id uuid primary key default gen_random_uuid(),

    driver_id uuid not null
        references public.driver_profiles(user_id)
        on delete cascade,

    category public.vehicle_category
        not null default 'standard',

    make text not null,

    model text not null,

    colour text not null,

    registration_number text not null unique,

    manufacture_year integer
        check (
            manufacture_year is null
            or manufacture_year between 1950 and 2100
        ),

    passenger_capacity integer
        not null default 4
        check (passenger_capacity between 1 and 20),

    vehicle_image_path text,

    is_verified boolean
        not null default false,

    is_active boolean
        not null default true,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 10. SERVICE AREAS
-- ============================================================

create table public.service_areas (

    id uuid primary key default gen_random_uuid(),

    name text not null,

    city text,

    state text,

    country text
        not null default 'Nigeria',

    area_type text
        not null default 'city'
        check (
            area_type in (
                'campus',
                'city',
                'town',
                'community',
                'airport',
                'transport_hub',
                'other'
            )
        ),

    center_latitude double precision,

    center_longitude double precision,

    radius_km numeric(8,2),

    is_active boolean
        not null default false,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now(),

    check (
        center_latitude is null
        or center_latitude between -90 and 90
    ),

    check (
        center_longitude is null
        or center_longitude between -180 and 180
    ),

    check (
        radius_km is null
        or radius_km > 0
    )

);


-- ============================================================
-- 11. RIDES
-- ============================================================

create table public.rides (

    id uuid primary key default gen_random_uuid(),

    passenger_id uuid not null
        references public.profiles(id),

    driver_id uuid
        references public.driver_profiles(user_id),

    vehicle_id uuid
        references public.vehicles(id),

    service_area_id uuid
        references public.service_areas(id),

    category public.vehicle_category
        not null default 'standard',

    status public.ride_status
        not null default 'requested',

    -- Pickup information

    pickup_address text not null,

    pickup_latitude double precision not null,

    pickup_longitude double precision not null,

    -- Destination information

    destination_address text not null,

    destination_latitude double precision not null,

    destination_longitude double precision not null,

    -- Distance and duration

    estimated_distance_meters integer,

    actual_distance_meters integer,

    estimated_duration_seconds integer,

    actual_duration_seconds integer,

    -- Financial information
    -- All monetary amounts are stored in kobo.

    estimated_fare_kobo bigint
        check (
            estimated_fare_kobo is null
            or estimated_fare_kobo >= 0
        ),

    final_fare_kobo bigint
        check (
            final_fare_kobo is null
            or final_fare_kobo >= 0
        ),

    currency text
        not null default 'NGN',

    -- Payment information

    payment_method public.payment_method
        not null default 'cash',

    -- Trip verification

    trip_pin_hash text,

    trip_pin_expires_at timestamptz,

    trip_pin_verified_at timestamptz,

    -- Important timestamps

    requested_at timestamptz
        not null default now(),

    accepted_at timestamptz,

    driver_arrived_at timestamptz,

    started_at timestamptz,

    completed_at timestamptz,

    cancelled_at timestamptz,

    cancellation_reason text,

    cancelled_by uuid
        references public.profiles(id),

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now(),

    check (
        pickup_latitude between -90 and 90
    ),

    check (
        pickup_longitude between -180 and 180
    ),

    check (
        destination_latitude between -90 and 90
    ),

    check (
        destination_longitude between -180 and 180
    ),

    check (
        estimated_distance_meters is null
        or estimated_distance_meters >= 0
    ),

    check (
        actual_distance_meters is null
        or actual_distance_meters >= 0
    ),

    check (
        estimated_duration_seconds is null
        or estimated_duration_seconds >= 0
    ),

    check (
        actual_duration_seconds is null
        or actual_duration_seconds >= 0
    )

);


-- ============================================================
-- 12. RIDE STATUS HISTORY
-- ============================================================

create table public.ride_status_history (

    id uuid primary key default gen_random_uuid(),

    ride_id uuid not null
        references public.rides(id)
        on delete cascade,

    previous_status public.ride_status,

    new_status public.ride_status
        not null,

    changed_by uuid
        references public.profiles(id),

    notes text,

    created_at timestamptz
        not null default now()

);


-- ============================================================
-- 13. PAYMENTS
-- ============================================================

create table public.payments (

    id uuid primary key default gen_random_uuid(),

    ride_id uuid not null
        references public.rides(id),

    passenger_id uuid not null
        references public.profiles(id),

    driver_id uuid
        references public.driver_profiles(user_id),

    provider text,

    provider_reference text unique,

    amount_kobo bigint
        not null
        check (amount_kobo >= 0),

    currency text
        not null default 'NGN',

    method public.payment_method
        not null,

    status public.payment_status
        not null default 'pending',

    paid_at timestamptz,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 14. EMERGENCY CONTACTS
-- ============================================================

create table public.emergency_contacts (

    id uuid primary key default gen_random_uuid(),

    user_id uuid not null
        references public.profiles(id)
        on delete cascade,

    contact_name text not null,

    phone text not null,

    relationship text,

    is_primary boolean
        not null default false,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now(),

    unique (user_id, phone)

);


-- ============================================================
-- 15. TRIP SHARE LINKS
-- ============================================================

create table public.trip_share_links (

    id uuid primary key default gen_random_uuid(),

    ride_id uuid not null
        references public.rides(id)
        on delete cascade,

    created_by uuid not null
        references public.profiles(id),

    -- Store a hash of the random share token.
    -- Never store the original public token.

    token_hash text not null unique,

    expires_at timestamptz not null,

    revoked_at timestamptz,

    created_at timestamptz
        not null default now()

);


-- ============================================================
-- 16. INDEXES
-- ============================================================

create index profiles_role_idx
on public.profiles(role);


create index driver_applications_user_idx
on public.driver_applications(user_id);


create index driver_applications_status_idx
on public.driver_applications(application_status);


create index driver_profiles_availability_idx
on public.driver_profiles(availability);


create index vehicles_driver_idx
on public.vehicles(driver_id);


create index service_areas_active_idx
on public.service_areas(is_active);


create index rides_passenger_idx
on public.rides(passenger_id);


create index rides_driver_idx
on public.rides(driver_id);


create index rides_status_idx
on public.rides(status);


create index rides_requested_idx
on public.rides(requested_at desc);


create index ride_history_ride_idx
on public.ride_status_history(ride_id, created_at desc);


create index payments_ride_idx
on public.payments(ride_id);


create index payments_passenger_idx
on public.payments(passenger_id);


create index emergency_contacts_user_idx
on public.emergency_contacts(user_id);


create index trip_share_ride_idx
on public.trip_share_links(ride_id);


-- ============================================================
-- 17. UPDATED_AT TRIGGERS
-- ============================================================

create trigger profiles_updated_at
before update on public.profiles
for each row
execute function public.set_updated_at();


create trigger driver_applications_updated_at
before update on public.driver_applications
for each row
execute function public.set_updated_at();


create trigger driver_profiles_updated_at
before update on public.driver_profiles
for each row
execute function public.set_updated_at();


create trigger vehicles_updated_at
before update on public.vehicles
for each row
execute function public.set_updated_at();


create trigger service_areas_updated_at
before update on public.service_areas
for each row
execute function public.set_updated_at();


create trigger rides_updated_at
before update on public.rides
for each row
execute function public.set_updated_at();


create trigger payments_updated_at
before update on public.payments
for each row
execute function public.set_updated_at();


create trigger emergency_contacts_updated_at
before update on public.emergency_contacts
for each row
execute function public.set_updated_at();


-- ============================================================
-- 18. ENABLE ROW LEVEL SECURITY
-- ============================================================

alter table public.profiles enable row level security;

alter table public.driver_applications enable row level security;

alter table public.driver_profiles enable row level security;

alter table public.vehicles enable row level security;

alter table public.service_areas enable row level security;

alter table public.rides enable row level security;

alter table public.ride_status_history enable row level security;

alter table public.payments enable row level security;

alter table public.emergency_contacts enable row level security;

alter table public.trip_share_links enable row level security;


-- ============================================================
-- 19. PROFILE POLICIES
-- ============================================================

create policy "Users can view their own profile"

on public.profiles

for select

to authenticated

using (
    id = (select auth.uid())
    or (select public.is_admin())
);


create policy "Admins can update profiles"

on public.profiles

for update

to authenticated

using (
    (select public.is_admin())
)

with check (
    (select public.is_admin())
);


-- Restrict which columns ordinary authenticated users
-- may update. Users cannot change their own role or
-- administrator-controlled account status.

revoke update on public.profiles from authenticated;

grant update (
    first_name,
    last_name,
    phone,
    avatar_url,
    updated_at
)
on public.profiles
to authenticated;


-- ============================================================
-- 20. DRIVER APPLICATION POLICIES
-- ============================================================

create policy "Users can submit driver applications"

on public.driver_applications

for insert

to authenticated

with check (
    user_id = (select auth.uid())
    and application_status = 'pending'
    and reviewed_by is null
    and reviewed_at is null
);


create policy "Users can view their own applications"

on public.driver_applications

for select

to authenticated

using (
    user_id = (select auth.uid())
    or (select public.is_admin())
);


create policy "Admins can review driver applications"

on public.driver_applications

for update

to authenticated

using (
    (select public.is_admin())
)

with check (
    (select public.is_admin())
);


-- ============================================================
-- 21. DRIVER PROFILE POLICIES
-- ============================================================

create policy "Drivers can view their own driver profile"

on public.driver_profiles

for select

to authenticated

using (
    user_id = (select auth.uid())
    or (select public.is_admin())
);


create policy "Drivers can view their own vehicle records"

on public.vehicles

for select

to authenticated

using (
    driver_id = (select auth.uid())
    or (select public.is_admin())
);


-- ============================================================
-- 22. SERVICE AREA POLICIES
-- ============================================================

create policy "Anyone can view active service areas"

on public.service_areas

for select

to anon, authenticated

using (
    is_active = true
    or (select public.is_admin())
);


create policy "Admins can manage service areas"

on public.service_areas

for all

to authenticated

using (
    (select public.is_admin())
)

with check (
    (select public.is_admin())
);


-- ============================================================
-- 23. RIDE POLICIES
-- ============================================================

create policy "Passengers and assigned drivers can view rides"

on public.rides

for select

to authenticated

using (

    passenger_id = (select auth.uid())

    or driver_id = (select auth.uid())

    or (select public.is_admin())

);


-- Ride creation, assignment, status changes, fare changes,
-- PIN verification and cancellation must go through
-- trusted backend functions.
--
-- No direct client insert/update/delete policies are
-- intentionally provided here.


-- ============================================================
-- 24. RIDE STATUS HISTORY POLICIES
-- ============================================================

create policy "Ride participants can view ride history"

on public.ride_status_history

for select

to authenticated

using (

    exists (

        select 1

        from public.rides

        where rides.id = ride_status_history.ride_id

        and (

            rides.passenger_id = (select auth.uid())

            or rides.driver_id = (select auth.uid())

        )

    )

    or (select public.is_admin())

);


-- No direct client insert/update/delete policies.
-- Backend functions will create history records.


-- ============================================================
-- 25. PAYMENT POLICIES
-- ============================================================

create policy "Payment participants can view payments"

on public.payments

for select

to authenticated

using (

    passenger_id = (select auth.uid())

    or driver_id = (select auth.uid())

    or (select public.is_admin())

);


-- Payment creation and updates must be handled by
-- trusted backend payment functions and verified webhooks.


-- ============================================================
-- 26. EMERGENCY CONTACT POLICIES
-- ============================================================

create policy "Users can view their emergency contacts"

on public.emergency_contacts

for select

to authenticated

using (
    user_id = (select auth.uid())
    or (select public.is_admin())
);


create policy "Users can add their emergency contacts"

on public.emergency_contacts

for insert

to authenticated

with check (
    user_id = (select auth.uid())
);


create policy "Users can update their emergency contacts"

on public.emergency_contacts

for update

to authenticated

using (
    user_id = (select auth.uid())
)

with check (
    user_id = (select auth.uid())
);


create policy "Users can delete their emergency contacts"

on public.emergency_contacts

for delete

to authenticated

using (
    user_id = (select auth.uid())
);


-- ============================================================
-- 27. TRIP SHARE LINK POLICIES
-- ============================================================

create policy "Trip owners can view their share links"

on public.trip_share_links

for select

to authenticated

using (
    created_by = (select auth.uid())
    or (select public.is_admin())
);


-- Share link creation, revocation and public access
-- must be implemented through trusted backend functions.
-- The public token must never be exposed as a database
-- column or made directly accessible through anonymous RLS.


-- ============================================================
-- 28. TABLE PERMISSIONS
-- ============================================================

grant select on public.profiles
to authenticated;

grant select on public.driver_applications
to authenticated;

grant insert (
    user_id,
    full_name,
    phone,
    residential_address,
    city,
    state,
    driving_experience_years,
    licence_storage_path,
    identification_storage_path,
    additional_information
)
on public.driver_applications
to authenticated;

grant select on public.driver_profiles
to authenticated;

grant select on public.vehicles
to authenticated;

grant select on public.service_areas
to anon, authenticated;

grant select on public.rides
to authenticated;

grant select on public.ride_status_history
to authenticated;

grant select on public.payments
to authenticated;

grant select on public.emergency_contacts
to authenticated;

grant insert (
    user_id,
    contact_name,
    phone,
    relationship,
    is_primary
)
on public.emergency_contacts
to authenticated;

grant update (
    contact_name,
    phone,
    relationship,
    is_primary,
    updated_at
)
on public.emergency_contacts
to authenticated;

grant delete on public.emergency_contacts
to authenticated;

grant select on public.trip_share_links
to authenticated;


-- ============================================================
-- 29. COMPLETE
-- ============================================================

commit;


-- ============================================================
-- WAYLO INITIAL DATABASE SCHEMA CREATED
-- ============================================================

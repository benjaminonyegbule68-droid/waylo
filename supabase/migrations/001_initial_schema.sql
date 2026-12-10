-- ============================================================
-- WAYLO
-- INITIAL DATABASE SCHEMA
-- Migration: 001_initial_schema.sql
-- Database: Supabase PostgreSQL
--
-- FRESH INSTALL ONLY.
-- DO NOT RUN THIS MIGRATION MORE THAN ONCE.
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
        not null default now(),

    constraint profiles_first_name_length
        check (char_length(first_name) <= 100),

    constraint profiles_last_name_length
        check (char_length(last_name) <= 100)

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

        left(
            coalesce(
                new.raw_user_meta_data ->> 'first_name',
                ''
            ),
            100
        ),

        left(
            coalesce(
                new.raw_user_meta_data ->> 'last_name',
                ''
            ),
            100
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


revoke all on function public.is_admin()
from public;

grant execute on function public.is_admin()
to authenticated;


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
            or driving_experience_years between 0 and 80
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
        not null default now(),

    constraint application_review_consistency
        check (
            (
                application_status in ('pending', 'under_review')
                and reviewed_at is null
                and reviewed_by is null
            )
            or
            (
                application_status in ('approved', 'rejected', 'suspended')
                and reviewed_at is not null
                and reviewed_by is not null
            )
        )

);


create unique index driver_one_active_application_idx

on public.driver_applications(user_id)

where application_status in ('pending', 'under_review');


-- ============================================================
-- 8. APPROVED DRIVER PROFILES
-- ============================================================

create table public.driver_profiles (

    user_id uuid primary key
        references public.profiles(id)
        on delete cascade,

    application_id uuid not null unique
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


-- A driver profile must belong to the user whose
-- application was approved.

create or replace function public.validate_driver_profile_application()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare

    application_user uuid;
    application_status_value public.driver_application_status;
    profile_role public.account_role;

begin

    select user_id, application_status

    into application_user, application_status_value

    from public.driver_applications

    where id = new.application_id;


    select role

    into profile_role

    from public.profiles

    where id = new.user_id;


    if application_user is distinct from new.user_id then

        raise exception 'Driver application does not belong to this user';

    end if;


    if application_status_value is distinct from 'approved' then

        raise exception 'Driver application has not been approved';

    end if;


    if profile_role is distinct from 'driver' then

        raise exception 'User must have driver account role';

    end if;


    return new;

end;
$$;


create trigger validate_driver_profile_application_trigger

before insert or update of user_id, application_id

on public.driver_profiles

for each row

execute function public.validate_driver_profile_application();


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

    registration_number text not null,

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
        not null default false,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now(),

    check (length(trim(registration_number)) > 0)

);


-- Registration numbers must be unique regardless of case.

create unique index vehicles_registration_number_unique_idx

on public.vehicles(lower(trim(registration_number)));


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

    pickup_address text not null,

    pickup_latitude double precision not null,

    pickup_longitude double precision not null,

    destination_address text not null,

    destination_latitude double precision not null,

    destination_longitude double precision not null,

    estimated_distance_meters integer,

    actual_distance_meters integer,

    estimated_duration_seconds integer,

    actual_duration_seconds integer,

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

    payment_method public.payment_method
        not null default 'cash',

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
-- 12. RIDE SECURITY
-- ============================================================

create table public.ride_security (

    ride_id uuid primary key
        references public.rides(id)
        on delete cascade,

    trip_pin_hash text,

    trip_pin_expires_at timestamptz,

    trip_pin_verified_at timestamptz,

    pin_attempt_count integer
        not null default 0
        check (pin_attempt_count between 0 and 20),

    locked_until timestamptz,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 13. RIDE STATUS HISTORY
-- ============================================================

create table public.ride_status_history (

    id uuid primary key default gen_random_uuid(),

    ride_id uuid not null
        references public.rides(id)
        on delete cascade,

    previous_status public.ride_status,

    new_status public.ride_status not null,

    changed_by uuid
        references public.profiles(id),

    notes text,

    created_at timestamptz
        not null default now()

);


-- Record both initial ride creation and later status changes.

create or replace function public.record_ride_status_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin

    if tg_op = 'INSERT' then

        insert into public.ride_status_history (
            ride_id,
            previous_status,
            new_status,
            changed_by
        )

        values (
            new.id,
            null,
            new.status,
            auth.uid()
        );

    elsif old.status is distinct from new.status then

        insert into public.ride_status_history (
            ride_id,
            previous_status,
            new_status,
            changed_by
        )

        values (
            new.id,
            old.status,
            new.status,
            auth.uid()
        );

    end if;

    return new;

end;
$$;


create trigger ride_status_change_history

after insert or update of status

on public.rides

for each row

execute function public.record_ride_status_change();


-- ============================================================
-- 14. PAYMENTS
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

    method public.payment_method not null,

    status public.payment_status
        not null default 'pending',

    paid_at timestamptz,

    created_at timestamptz
        not null default now(),

    updated_at timestamptz
        not null default now()

);


-- ============================================================
-- 15. EMERGENCY CONTACTS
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


create unique index emergency_contacts_one_primary_idx

on public.emergency_contacts(user_id)

where is_primary = true;


-- ============================================================
-- 16. TRIP SHARE LINKS
-- ============================================================

create table public.trip_share_links (

    id uuid primary key default gen_random_uuid(),

    ride_id uuid not null
        references public.rides(id)
        on delete cascade,

    created_by uuid not null
        references public.profiles(id),

    expires_at timestamptz not null,

    revoked_at timestamptz,

    created_at timestamptz
        not null default now()

);


create table public.trip_share_secrets (

    share_link_id uuid primary key
        references public.trip_share_links(id)
        on delete cascade,

    token_hash text not null unique,

    created_at timestamptz
        not null default now()

);


-- ============================================================
-- 17. SAFETY TRACE
-- ============================================================

create table public.safety_sessions (

    id uuid primary key default gen_random_uuid(),

    user_id uuid not null
        references public.profiles(id)
        on delete cascade,

    ride_id uuid
        references public.rides(id)
        on delete set null,

    emergency_contact_id uuid
        references public.emergency_contacts(id)
        on delete set null,

    session_status text
        not null default 'active'
        check (
            session_status in (
                'active',
                'closed',
                'revoked',
                'expired'
            )
        ),

    started_at timestamptz
        not null default now(),

    expires_at timestamptz not null,

    closed_at timestamptz,

    created_at timestamptz
        not null default now()

);


create table public.location_history (

    id uuid primary key default gen_random_uuid(),

    user_id uuid not null
        references public.profiles(id)
        on delete cascade,

    ride_id uuid
        references public.rides(id)
        on delete cascade,

    safety_session_id uuid
        references public.safety_sessions(id)
        on delete cascade,

    latitude double precision not null,

    longitude double precision not null,

    accuracy_meters double precision,

    recorded_at timestamptz
        not null default now(),

    check (latitude between -90 and 90),

    check (longitude between -180 and 180),

    check (
        accuracy_meters is null
        or accuracy_meters >= 0
    )

);


create table public.safety_share_tokens (

    id uuid primary key default gen_random_uuid(),

    safety_session_id uuid not null
        references public.safety_sessions(id)
        on delete cascade,

    token_hash text not null unique,

    expires_at timestamptz not null,

    revoked_at timestamptz,

    created_at timestamptz
        not null default now()

);


create table public.safety_access_logs (

    id uuid primary key default gen_random_uuid(),

    safety_session_id uuid not null
        references public.safety_sessions(id)
        on delete cascade,

    access_type text not null
        check (
            access_type in (
                'link_opened',
                'location_viewed',
                'session_revoked',
                'session_closed',
                'notification_sent'
            )
        ),

    accessed_at timestamptz
        not null default now(),

    metadata jsonb
        not null default '{}'::jsonb

);


-- ============================================================
-- 18. ADMIN AUDIT LOG
-- ============================================================

create table public.admin_audit_logs (

    id uuid primary key default gen_random_uuid(),

    admin_id uuid
        references public.profiles(id)
        on delete set null,

    action text not null,

    target_table text,

    target_id text,

    description text,

    metadata jsonb
        not null default '{}'::jsonb,

    ip_address inet,

    created_at timestamptz
        not null default now()

);


-- ============================================================
-- 19. RELATIONSHIP VALIDATION
-- ============================================================

create or replace function public.validate_ride_relationships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare

    passenger_role public.account_role;
    passenger_active boolean;

    driver_role public.account_role;
    driver_active boolean;

    driver_verified boolean;

    vehicle_driver_id uuid;
    vehicle_verified boolean;
    vehicle_active boolean;
    vehicle_category_value public.vehicle_category;

begin

    select role, is_active

    into passenger_role, passenger_active

    from public.profiles

    where id = new.passenger_id;


    -- Drivers may also book rides as passengers.

    if passenger_role not in ('passenger', 'driver')
       or passenger_active is distinct from true then

        raise exception 'Invalid passenger account';

    end if;


    if new.driver_id is not null then

        select
            p.role,
            p.is_active,
            dp.is_verified

        into
            driver_role,
            driver_active,
            driver_verified

        from public.profiles p

        join public.driver_profiles dp
            on dp.user_id = p.id

        where p.id = new.driver_id;


        if driver_role is distinct from 'driver'
           or driver_active is distinct from true
           or driver_verified is distinct from true then

            raise exception 'Driver is not approved and verified';

        end if;


        if new.vehicle_id is null then

            raise exception 'Assigned rides require a vehicle';

        end if;


        select
            driver_id,
            is_verified,
            is_active,
            category

        into
            vehicle_driver_id,
            vehicle_verified,
            vehicle_active,
            vehicle_category_value

        from public.vehicles

        where id = new.vehicle_id;


        if vehicle_driver_id is distinct from new.driver_id
           or vehicle_verified is distinct from true
           or vehicle_active is distinct from true
           or vehicle_category_value is distinct from new.category then

            raise exception 'Vehicle is not valid for this ride';

        end if;


    elsif new.vehicle_id is not null then

        raise exception 'A vehicle cannot be assigned without a driver';

    end if;


    return new;

end;
$$;


create trigger validate_ride_relationships_trigger

before insert or update of passenger_id, driver_id, vehicle_id, category

on public.rides

for each row

execute function public.validate_ride_relationships();


-- Validate payment ownership against the associated ride.

create or replace function public.validate_payment_relationships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare

    ride_passenger uuid;
    ride_driver uuid;

begin

    select passenger_id, driver_id

    into ride_passenger, ride_driver

    from public.rides

    where id = new.ride_id;


    if ride_passenger is null then

        raise exception 'Ride does not exist';

    end if;


    if new.passenger_id is distinct from ride_passenger then

        raise exception 'Payment passenger does not match ride';

    end if;


    if new.driver_id is distinct from ride_driver then

        raise exception 'Payment driver does not match ride';

    end if;


    return new;

end;
$$;


create trigger validate_payment_relationships_trigger

before insert or update of ride_id, passenger_id, driver_id

on public.payments

for each row

execute function public.validate_payment_relationships();


-- ============================================================
-- 20. INDEXES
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

create index payments_driver_idx
on public.payments(driver_id);

create index emergency_contacts_user_idx
on public.emergency_contacts(user_id);

create index trip_share_ride_idx
on public.trip_share_links(ride_id);

create index safety_sessions_user_idx
on public.safety_sessions(user_id);

create index location_history_user_time_idx
on public.location_history(user_id, recorded_at desc);

create index location_history_ride_time_idx
on public.location_history(ride_id, recorded_at desc);

create index safety_tokens_session_idx
on public.safety_share_tokens(safety_session_id);

create index safety_logs_session_idx
on public.safety_access_logs(safety_session_id, accessed_at desc);

create index admin_audit_created_idx
on public.admin_audit_logs(created_at desc);


-- ============================================================
-- 21. UPDATED_AT TRIGGERS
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

create trigger ride_security_updated_at
before update on public.ride_security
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
-- 22. ENABLE ROW LEVEL SECURITY
-- ============================================================

alter table public.profiles enable row level security;

alter table public.driver_applications enable row level security;

alter table public.driver_profiles enable row level security;

alter table public.vehicles enable row level security;

alter table public.service_areas enable row level security;

alter table public.rides enable row level security;

alter table public.ride_security enable row level security;

alter table public.ride_status_history enable row level security;

alter table public.payments enable row level security;

alter table public.emergency_contacts enable row level security;

alter table public.trip_share_links enable row level security;

alter table public.trip_share_secrets enable row level security;

alter table public.safety_sessions enable row level security;

alter table public.location_history enable row level security;

alter table public.safety_share_tokens enable row level security;

alter table public.safety_access_logs enable row level security;

alter table public.admin_audit_logs enable row level security;


-- ============================================================
-- 23. PROFILE POLICIES
-- ============================================================

create policy "Users can view their own profile"

on public.profiles

for select

to authenticated

using (
    id = (select auth.uid())
    or (select public.is_admin())
);


create policy "Users can update their own profile"

on public.profiles

for update

to authenticated

using (
    id = (select auth.uid())
)

with check (
    id = (select auth.uid())
);


-- ============================================================
-- 24. DRIVER APPLICATION POLICIES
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


-- Application reviews are backend-controlled.


-- ============================================================
-- 25. DRIVER PROFILE POLICIES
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
-- 26. SERVICE AREA POLICIES
-- ============================================================

-- Anonymous visitors can only see active service areas.

create policy "Public can view active service areas"

on public.service_areas

for select

to anon

using (
    is_active = true
);


-- Authenticated users can see active areas.
-- Administrators can also see inactive areas.

create policy "Authenticated users can view service areas"

on public.service_areas

for select

to authenticated

using (
    is_active = true
    or (select public.is_admin())
);


-- ============================================================
-- 27. RIDE POLICIES
-- ============================================================

create policy "Ride participants can view their rides"

on public.rides

for select

to authenticated

using (
    passenger_id = (select auth.uid())
    or driver_id = (select auth.uid())
    or (select public.is_admin())
);


-- Ride creation, assignment, cancellation, status changes
-- and fare changes are handled by trusted backend functions.


-- ============================================================
-- 28. RIDE STATUS HISTORY POLICIES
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


-- ============================================================
-- 29. PAYMENT POLICIES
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


-- ============================================================
-- 30. EMERGENCY CONTACT POLICIES
-- ============================================================

create policy "Users can view their own emergency contacts"

on public.emergency_contacts

for select

to authenticated

using (
    user_id = (select auth.uid())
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
-- 31. TRIP SHARE POLICIES
-- ============================================================

create policy "Users can view their own trip share links"

on public.trip_share_links

for select

to authenticated

using (
    created_by = (select auth.uid())
);


-- Share-token validation is handled by trusted backend functions.


-- ============================================================
-- 32. CLIENT TABLE PERMISSIONS
-- ============================================================

revoke all on public.profiles
from anon, authenticated;

revoke all on public.driver_applications
from anon, authenticated;

revoke all on public.driver_profiles
from anon, authenticated;

revoke all on public.vehicles
from anon, authenticated;

revoke all on public.service_areas
from anon, authenticated;

revoke all on public.rides
from anon, authenticated;

revoke all on public.ride_security
from anon, authenticated;

revoke all on public.ride_status_history
from anon, authenticated;

revoke all on public.payments
from anon, authenticated;

revoke all on public.emergency_contacts
from anon, authenticated;

revoke all on public.trip_share_links
from anon, authenticated;

revoke all on public.trip_share_secrets
from anon, authenticated;

revoke all on public.safety_sessions
from anon, authenticated;

revoke all on public.location_history
from anon, authenticated;

revoke all on public.safety_share_tokens
from anon, authenticated;

revoke all on public.safety_access_logs
from anon, authenticated;

revoke all on public.admin_audit_logs
from anon, authenticated;


-- PROFILES

grant select (
    id,
    role,
    first_name,
    last_name,
    phone,
    avatar_url,
    is_active,
    created_at,
    updated_at
)
on public.profiles
to authenticated;


grant update (
    first_name,
    last_name,
    phone,
    avatar_url
)
on public.profiles
to authenticated;


-- DRIVER APPLICATIONS
-- Storage paths are deliberately excluded from client SELECT access.

grant select (
    id,
    user_id,
    application_status,
    full_name,
    phone,
    residential_address,
    city,
    state,
    driving_experience_years,
    additional_information,
    reviewed_by,
    reviewed_at,
    rejection_reason,
    created_at,
    updated_at
)
on public.driver_applications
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


-- DRIVER PROFILES

grant select
on public.driver_profiles
to authenticated;


-- VEHICLES

grant select
on public.vehicles
to authenticated;


-- SERVICE AREAS

grant select
on public.service_areas
to anon, authenticated;


-- RIDES

grant select
on public.rides
to authenticated;


-- RIDE HISTORY

grant select
on public.ride_status_history
to authenticated;


-- PAYMENTS

grant select
on public.payments
to authenticated;


-- EMERGENCY CONTACTS

grant select, delete
on public.emergency_contacts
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
    is_primary
)
on public.emergency_contacts
to authenticated;


-- TRIP SHARE LINKS

grant select
on public.trip_share_links
to authenticated;


-- NO CLIENT ACCESS IS GRANTED TO:
--
-- ride_security
-- trip_share_secrets
-- safety_sessions
-- location_history
-- safety_share_tokens
-- safety_access_logs
-- admin_audit_logs
--
-- These tables are trusted-backend-only.


-- ============================================================
-- 33. COMPLETE
-- ============================================================

commit;


-- ============================================================
-- WAYLO INITIAL DATABASE SCHEMA CREATED
-- ============================================================

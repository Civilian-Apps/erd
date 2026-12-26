-- Written by `scripts/postgres.sh scripts/schema.sh` from the migrations. Nobody edits it.
--
-- PostgreSQL database dump
--



SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: analytics; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA analytics;


ALTER SCHEMA analytics OWNER TO owner;

--
-- Name: audit; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA audit;


ALTER SCHEMA audit OWNER TO owner;

--
-- Name: auth; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA auth;


ALTER SCHEMA auth OWNER TO owner;

--
-- Name: better_auth; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA better_auth;


ALTER SCHEMA better_auth OWNER TO owner;

--
-- Name: billing; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA billing;


ALTER SCHEMA billing OWNER TO owner;

--
-- Name: core; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA core;


ALTER SCHEMA core OWNER TO owner;

--
-- Name: encryption; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA encryption;


ALTER SCHEMA encryption OWNER TO owner;

--
-- Name: files; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA files;


ALTER SCHEMA files OWNER TO owner;

--
-- Name: graphile_worker; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA graphile_worker;


ALTER SCHEMA graphile_worker OWNER TO owner;

--
-- Name: identity; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA identity;


ALTER SCHEMA identity OWNER TO owner;

--
-- Name: integrations; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA integrations;


ALTER SCHEMA integrations OWNER TO owner;

--
-- Name: realtime; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA realtime;


ALTER SCHEMA realtime OWNER TO owner;

--
-- Name: work; Type: SCHEMA; Schema: -; Owner: owner
--

CREATE SCHEMA work;


ALTER SCHEMA work OWNER TO owner;

--
-- Name: job_spec; Type: TYPE; Schema: graphile_worker; Owner: owner
--

CREATE TYPE graphile_worker.job_spec AS (
	identifier text,
	payload json,
	queue_name text,
	run_at timestamp with time zone,
	max_attempts smallint,
	job_key text,
	priority smallint,
	flags text[]
);


ALTER TYPE graphile_worker.job_spec OWNER TO owner;

--
-- Name: caller; Type: TYPE; Schema: identity; Owner: owner
--

CREATE TYPE identity.caller AS (
	caller_id uuid,
	principal text,
	org_id uuid,
	org_closed boolean,
	on_behalf_of uuid[],
	parent_agents uuid[],
	credential text,
	credential_id uuid,
	client text,
	session_id uuid,
	person_behind uuid,
	signed_in_at timestamp with time zone,
	privileges text[],
	refused_because text
);


ALTER TYPE identity.caller OWNER TO owner;

--
-- Name: announce(); Type: FUNCTION; Schema: audit; Owner: owner
--

CREATE FUNCTION audit.announce() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    perform realtime.signal(new.org_id, 'audit_entries');
    return null;
end
$$;


ALTER FUNCTION audit.announce() OWNER TO owner;

--
-- Name: check_outcome(); Type: FUNCTION; Schema: audit; Owner: owner
--

CREATE FUNCTION audit.check_outcome() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if new.status is null or not exists (
        select from audit.entries as first
        where first.id = new.follows and first.status is null
            and first.org_id is not distinct from new.org_id
            and first.person_id is not distinct from new.person_id
    ) then
        raise 'An outcome needs a status and an entry of the same owner that has none.';
    end if;
    return new;
end
$$;


ALTER FUNCTION audit.check_outcome() OWNER TO owner;

--
-- Name: record(text, bigint, jsonb, uuid); Type: FUNCTION; Schema: audit; Owner: owner
--

CREATE FUNCTION audit.record(operation text, status bigint, objects jsonb, follows uuid DEFAULT NULL::uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    entry uuid;
begin
    insert into audit.entries (
        org_id, person_id, caller, principal, on_behalf_of, parent_agents, credential, client,
        session_id, operation, status, objects, follows
    )
    select who.*, record.operation, record.status, record.objects, record.follows
    from (
        select
            org_id, case when org_id is null then caller_id end, caller_id, principal, on_behalf_of,
            parent_agents, credential, client, session_id
        from identity.caller()
        where record.follows is null and caller_id is not null
        union all
        select
            org_id, person_id, caller, principal, on_behalf_of, parent_agents, credential, client,
            session_id
        from audit.entries
        where id = record.follows
            and exists (
                select from identity.caller() as writer
                where writer.caller_id is null or writer.org_id = entries.org_id
                    or writer.caller_id = entries.person_id
            )
    ) as who
    returning id into entry;
    if entry is null then
        raise 'An audit entry needs a caller or the entry it follows.';
    end if;
    return entry;
end
$$;


ALTER FUNCTION audit.record(operation text, status bigint, objects jsonb, follows uuid) OWNER TO owner;

--
-- Name: record_system(text, uuid, text, bigint, jsonb, uuid); Type: FUNCTION; Schema: audit; Owner: owner
--

CREATE FUNCTION audit.record_system(client text, org uuid, operation text, status bigint, objects jsonb, follows uuid DEFAULT NULL::uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    entry uuid;
begin
    if exists (
        select from identity.caller()
        where caller_id is not null and org is not null and org is distinct from org_id
    ) then
        raise 'A request writes only in the log of its own organisation.';
    end if;
    insert into audit.entries (principal, client, org_id, operation, status, objects, follows)
    values (
        'system', record_system.client, org, record_system.operation, record_system.status,
        record_system.objects, record_system.follows
    )
    returning id into entry;
    return entry;
end
$$;


ALTER FUNCTION audit.record_system(client text, org uuid, operation text, status bigint, objects jsonb, follows uuid) OWNER TO owner;

--
-- Name: deleted_in_directory(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.deleted_in_directory() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    update better_auth.member set "deletedInDirectory" = old."connectionId"
    where "organizationId"::text = old."provisioningDomainId" and "userId" = old."userId";
    return null;
end
$$;


ALTER FUNCTION auth.deleted_in_directory() OWNER TO owner;

--
-- Name: inviter_may_give(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.inviter_may_give() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    given constant text[] := identity.privileges_of(
        string_to_array(new.role, ','), new."organizationId"
    );
begin
    if not exists (
        select from identity.rights_of(new."organizationId", new."inviterId") as inviter
        where inviter.refused_because is null and given <@ inviter.privileges
            and ('privileges.grant' = any(inviter.privileges) or not identity.is_sensitive(given))
    ) then
        raise sqlstate 'GUARD'
        using constraint = 'inviter_may_give',
            message = 'Whoever sent the invitation may no longer give its role.';
    end if;
    return new;
end
$$;


ALTER FUNCTION auth.inviter_may_give() OWNER TO owner;

--
-- Name: key_issued(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.key_issued() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    raise insufficient_privilege
    using constraint = 'key_issued', message = 'Only whoever ordered a key has it issued, once.';
end
$$;


ALTER FUNCTION auth.key_issued() OWNER TO owner;

--
-- Name: lift_stop(uuid, uuid); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.lift_stop(org uuid, lifted_by uuid) RETURNS uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    stop uuid;
begin
    perform auth.lock_org(org);
    update auth.org_stops set lifted_by = lift_stop.lifted_by, lifted_at = now()
    where org_id = org and lifted_at is null
    returning id into stop;
    return stop;
end
$$;


ALTER FUNCTION auth.lift_stop(org uuid, lifted_by uuid) OWNER TO owner;

--
-- Name: lock_memberships(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.lock_memberships() RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select pg_advisory_xact_lock(hashtextextended('memberships', 0))
$$;


ALTER FUNCTION auth.lock_memberships() OWNER TO owner;

--
-- Name: lock_org(uuid); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.lock_org(org uuid) RETURNS boolean
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select true from better_auth.organization where id = org for no key update
$$;


ALTER FUNCTION auth.lock_org(org uuid) OWNER TO owner;

--
-- Name: member_back(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.member_back() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    address text;
    address_hash text;
    is_person boolean;
begin
    select email, "addressHash", kind = 'person' into address, address_hash, is_person
    from better_auth."user" where id = new."userId";
    if is_person and address_hash is null then
        raise not_null_violation using message = 'A person joins with a hash of their address.';
    end if;
    if exists (
        select from auth.removals_of(new."organizationId", new."userId") as removal
        where not exists (
            select from better_auth.invitation
            where "organizationId" = new."organizationId" and email = address
                and status in ('pending', 'accepted') and "expiresAt" > now()
                and "sentAt" > removal.removed_at
        )
    ) then
        raise sqlstate 'GUARD' using
            constraint = 'member_back', message = 'Somebody removed needs a new invitation.';
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.member_back() OWNER TO owner;

--
-- Name: member_left(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.member_left() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if auth.lock_org(old."organizationId") is null then
        return null;
    end if;
    update auth.keys set withdrawn_at = now()
    where org_id = old."organizationId" and old."userId" in (agent_id, person_id)
        and withdrawn_at is null;
    update auth.agent_connections set withdrawn_at = now()
    where org_id = old."organizationId" and old."userId" in (agent_id, person_id)
        and withdrawn_at is null;
    delete from auth.agent_sponsors
    where org_id = old."organizationId" and old."userId" in (agent_id, person_id);
    -- The time is that of the removal itself. The transaction may have begun before an invitation
    -- that is older than the removal.
    insert into auth.removals (org_id, person_id, removed_at, address_hash, company_account_hash)
    select
        old."organizationId", person.id, clock_timestamp(), person."addressHash",
        company."companyAccountHash"
    from better_auth."user" as person
    left join better_auth.account as company
        on company."userId" = person.id and company."companyAccountHash" is not null
    where person.id = old."userId" and person.kind = 'person';
    return null;
end
$$;


ALTER FUNCTION auth.member_left() OWNER TO owner;

--
-- Name: member_limit(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.member_limit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    most_members bigint;
    most_people bigint := billing.member_limit(new."organizationId");
    is_person boolean := (select kind = 'person' from better_auth."user" where id = new."userId");
    members bigint;
    people bigint;
begin
    select value into strict most_members from auth.app_limits where name = 'members_per_org';
    select count(*), count(*) filter (where account.kind = 'person') into members, people
    from better_auth.member
    join better_auth."user" as account on account.id = member."userId"
    where member."organizationId" = new."organizationId";
    if members > most_members or (is_person and people > most_people) then
        raise sqlstate 'GUARD'
        using constraint = 'member_limit', message = 'The organisation is full.';
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.member_limit() OWNER TO owner;

--
-- Name: org_limit(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.org_limit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $_$
declare
    most bigint;
    present bigint;
begin
    select value into strict most from auth.app_limits where name = tg_argv[0];
    execute format('select count(*) from %s where "organizationId" = $1', tg_relid::regclass)
    into present using new."organizationId";
    if present > most then
        raise sqlstate 'GUARD'
        using constraint = tg_name, message = 'The organisation can have no more of these.';
    end if;
    return null;
end
$_$;


ALTER FUNCTION auth.org_limit() OWNER TO owner;

--
-- Name: org_recorded(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.org_recorded() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if tg_op = 'INSERT' then
        perform audit.record_system(
            'auth.org_recorded', new.id, 'orgs.create', 200,
            jsonb_build_array(jsonb_build_object('type', 'org', 'id', new.id))
        );
    else
        perform audit.record_system(
            'auth.org_recorded', null, 'orgs.erase', 200,
            jsonb_build_array(jsonb_build_object('type', 'org', 'id', old.id))
        );
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.org_recorded() OWNER TO owner;

--
-- Name: owner_made(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.owner_made() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    gone uuid;
begin
    if exists (
        select from identity.all_members
        where org_id = new."organizationId" and user_id = new."userId" and refused_because is null
    ) then
        for gone in
            delete from better_auth.member using identity.all_members as kept
            where kept.org_id = new."organizationId" and kept.refused_because = 'switched_off'
                and member."organizationId" = kept.org_id and member."userId" = kept.user_id
            returning kept.user_id
        loop
            perform audit.record_system(
                'auth.owner_made', new."organizationId", 'users.remove', 200,
                jsonb_build_array(jsonb_build_object('type', 'person', 'id', gone))
            );
        end loop;
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.owner_made() OWNER TO owner;

--
-- Name: owner_stays(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.owner_stays() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if 'owner' = any(string_to_array(new.role, ','))
        or not exists (select from better_auth.organization where id = old."organizationId")
        or exists (
            select from identity.all_members as member
            where member.org_id = old."organizationId" and 'owner' = any(member.roles)
                and member.refused_because is null
        )
    then
        return null;
    end if;
    raise sqlstate 'GUARD'
    using constraint = 'owner_stays', message = 'An organisation needs an owner.';
end
$$;


ALTER FUNCTION auth.owner_stays() OWNER TO owner;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: removals; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.removals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    person_id uuid,
    removed_at timestamp with time zone DEFAULT now() NOT NULL,
    address_hash text,
    company_account_hash text
);

ALTER TABLE ONLY auth.removals FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.removals OWNER TO owner;

--
-- Name: removals_of(uuid, uuid); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.removals_of(org uuid, person uuid) RETURNS SETOF auth.removals
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select removals.*
    from auth.removals
    join better_auth."user" as account on account.id = person
    where removals.org_id = org and (
        removals.person_id = person
        or removals.address_hash = account."addressHash"
        or removals.company_account_hash in (
            select "companyAccountHash" from better_auth.account where "userId" = person
        )
    )
$$;


ALTER FUNCTION auth.removals_of(org uuid, person uuid) OWNER TO owner;

--
-- Name: resume_agents(uuid, uuid); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.resume_agents(org uuid, agent uuid) RETURNS SETOF uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    perform auth.lock_org(org);
    if exists (select from auth.org_stops where org_id = org and lifted_at is null) then
        perform identity.refuse('org_stopped');
    end if;
    return query delete from auth.agent_suspensions
    where org_id = org and set_as = 'stop' and (agent is null or agent_id = agent)
    returning agent_id;
end
$$;


ALTER FUNCTION auth.resume_agents(org uuid, agent uuid) OWNER TO owner;

--
-- Name: role_deleted(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.role_deleted() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    perform auth.lock_org(old."organizationId");
    if exists (
        select from better_auth.member
        where "organizationId" = old."organizationId"
            and old.role = any(string_to_array(role, ','))
        union all
        select from better_auth.invitation
        where "organizationId" = old."organizationId"
            and old.role = any(string_to_array(role, ','))
            and status = 'pending' and "expiresAt" > now()
    ) then
        raise sqlstate 'GUARD'
        using constraint = 'role_deleted', message = 'Somebody has this role or is invited to it.';
    end if;
    delete from auth.tool_grants where org_id = old."organizationId" and role = old.role;
    return null;
end
$$;


ALTER FUNCTION auth.role_deleted() OWNER TO owner;

--
-- Name: role_exists(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.role_exists() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if exists (
        select from regexp_split_to_table(coalesce(new.role, ''), ',') as named (role)
        where not exists (select from auth.app_roles where name = named.role)
            and not exists (
                select from better_auth."organizationRole" as own
                where own."organizationId" = new."organizationId" and own.role = named.role
            )
    ) then
        raise sqlstate 'GUARD' using constraint = 'role_exists', message = 'There is no such role.';
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.role_exists() OWNER TO owner;

--
-- Name: role_fits(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.role_fits() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if exists (
        select from auth.app_roles
        where is_for_people_only and name = any(string_to_array(new.role, ','))
    ) and exists (
        select from better_auth."user" where id = new."userId" and kind = 'agent'
    ) then
        raise sqlstate 'GUARD'
        using constraint = 'role_fits', message = 'An agent cannot have this role.';
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.role_fits() OWNER TO owner;

--
-- Name: role_named(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.role_named() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if new.role = '' or new.role like '%,%'
        or exists (select from auth.app_roles where name = new.role)
    then
        raise sqlstate 'GUARD'
        using constraint = 'role_named', message = 'A role cannot have this name.';
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.role_named() OWNER TO owner;

--
-- Name: role_reads(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.role_reads() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if new.permission::jsonb @> '{"privilege": ["content.read"]}' then
        return null;
    end if;
    raise sqlstate 'GUARD'
    using constraint = 'role_reads', message = 'A role has to include content.read.';
end
$$;


ALTER FUNCTION auth.role_reads() OWNER TO owner;

--
-- Name: role_renamed(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.role_renamed() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    perform auth.lock_org(new."organizationId");
    update better_auth.member
    set role = array_to_string(array_replace(string_to_array(role, ','), old.role, new.role), ',')
    where "organizationId" = new."organizationId" and old.role = any(string_to_array(role, ','));
    update better_auth.invitation
    set role = array_to_string(array_replace(string_to_array(role, ','), old.role, new.role), ',')
    where "organizationId" = new."organizationId" and old.role = any(string_to_array(role, ','));
    update auth.tool_grants set role = new.role
    where org_id = new."organizationId" and role = old.role;
    return null;
end
$$;


ALTER FUNCTION auth.role_renamed() OWNER TO owner;

--
-- Name: stays_put(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.stays_put() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    raise sqlstate 'GUARD'
    using constraint = 'stays_put', message = 'This cannot be moved.';
end
$$;


ALTER FUNCTION auth.stays_put() OWNER TO owner;

--
-- Name: stop_org(uuid, text, uuid); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.stop_org(org uuid, reason text, stopped_by uuid) RETURNS uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    stop uuid;
begin
    if auth.lock_org(org) is null then
        raise 'There is no such organisation.';
    end if;
    insert into auth.org_stops (org_id, reason, stopped_by)
    values (org, stop_org.reason, stop_org.stopped_by)
    on conflict (org_id) where lifted_at is null do nothing
    returning id into stop;
    if stop is null then
        return (select id from auth.org_stops where org_id = org and lifted_at is null);
    end if;
    insert into auth.agent_suspensions (org_id, agent_id, set_as, set_by, reason)
    select org, agent_id, 'stop', stop_org.stopped_by, stop_org.reason
    from auth.agent_places where org_id = org
    -- Left from a stop that was lifted before.
    on conflict (org_id, agent_id, set_as) do update
    set set_by = excluded.set_by, set_at = excluded.set_at, reason = excluded.reason;
    -- So that they stay refused after the stop is lifted.
    update auth.keys set withdrawn_at = now()
    where org_id = org and kind = 'session' and withdrawn_at is null;
    update auth.agent_connections set withdrawn_at = now()
    where org_id = org and withdrawn_at is null;
    return stop;
end
$$;


ALTER FUNCTION auth.stop_org(org uuid, reason text, stopped_by uuid) OWNER TO owner;

--
-- Name: switched_on(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.switched_on() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if new.active and (tg_op = 'INSERT' or not old.active) then
        perform auth.lock_org(new."provisioningDomainId"::uuid);
        delete from auth.removals where id in (
            select id
            from auth.removals_of(new."provisioningDomainId"::uuid, new."userId")
        );
    end if;
    return null;
end
$$;


ALTER FUNCTION auth.switched_on() OWNER TO owner;

--
-- Name: take_turns(); Type: FUNCTION; Schema: auth; Owner: owner
--

CREATE FUNCTION auth.take_turns() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    -- At another level the rules would see the rows as they were before the turn came.
    if current_setting('transaction_isolation') <> 'read committed' then
        raise invalid_transaction_state
        using message = 'Memberships change only in a transaction that is read committed.';
    end if;
    perform auth.lock_memberships();
    return null;
end
$$;


ALTER FUNCTION auth.take_turns() OWNER TO owner;

--
-- Name: member_limit(uuid); Type: FUNCTION; Schema: billing; Owner: owner
--

CREATE FUNCTION billing.member_limit(org uuid) RETURNS bigint
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    subscribed text := (select plan from identity.plan_of(org) where status in ('trial', 'active'));
    most bigint;
begin
    if subscribed is null or not (select billing_on from core.app_mode()) then
        return null;
    end if;
    -- A plan nobody declared is an error, never a plan without a limit.
    select people into strict most from billing.plan_limits where plan = subscribed;
    return most;
end
$$;


ALTER FUNCTION billing.member_limit(org uuid) OWNER TO owner;

--
-- Name: app_mode(); Type: FUNCTION; Schema: core; Owner: owner
--

CREATE FUNCTION core.app_mode() RETURNS TABLE(sign_up text, org_creation text, billing_on boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select
        coalesce(max(app_settings.sign_up), 'invitation'),
        coalesce(max(app_settings.org_creation), 'operator'),
        coalesce(bool_or(app_settings.billing_on), false)
    from core.app_settings
$$;


ALTER FUNCTION core.app_mode() OWNER TO owner;

--
-- Name: changed_since(uuid, boolean); Type: FUNCTION; Schema: core; Owner: owner
--

CREATE FUNCTION core.changed_since(claim uuid, in_same_session boolean) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select exists (
        select from core.kept_answers as kept
        join identity.caller() as caller
            on caller.org_id = kept.org_id and caller.caller_id = kept.caller_id
        join audit.entries as own on own.id = kept.entry_id or own.follows = kept.entry_id
        cross join jsonb_array_elements(own.objects) as object
        join audit.entries as later
            on later.org_id = kept.org_id and later.id > kept.entry_id
            -- An entry has the time at which its transaction began, which may be before `own`.
            and later.created_at > own.created_at - interval '1 minute'
        where kept.id = claim
            and later.id <> own.id and later.follows is distinct from kept.entry_id
            and later.status < 400
            and later.objects @> jsonb_build_array(object)
            and case
                when in_same_session then later.caller = kept.caller_id
                    and later.session_id is not distinct from kept.session_id
                when object ->> 'id' = kept.new_id::text then later.caller = kept.caller_id
                else true
            end
    )
$$;


ALTER FUNCTION core.changed_since(claim uuid, in_same_session boolean) OWNER TO owner;

--
-- Name: count_call(text[], integer[]); Type: FUNCTION; Schema: core; Owner: owner
--

CREATE FUNCTION core.count_call(keys text[], most integer[]) RETURNS TABLE(key text, is_over boolean, seconds_left integer)
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    with asked as (
        select one.key, min(one.most) as most
        from unnest(keys, most) as one (key, most)
        group by one.key
    ),
    counted as (
        insert into core.call_counts as so_far (key, minute, calls)
        -- In one order, or two calls with the same keys could block each other.
        select asked.key, date_trunc('minute', statement_timestamp()), 1
        from asked order by asked.key
        on conflict (key) do update set
            -- A call that waited here may have begun in the minute before.
            minute = greatest(so_far.minute, excluded.minute),
            calls = case when so_far.minute < excluded.minute then 1 else so_far.calls + 1 end
        returning so_far.key, so_far.minute, so_far.calls
    )
    select
        counted.key,
        -- Without a limit nothing is allowed.
        (counted.calls <= asked.most) is not true,
        ceil(
            extract(epoch from counted.minute + interval '1 minute' - statement_timestamp())
        )::integer
    from counted join asked using (key)
$$;


ALTER FUNCTION core.count_call(keys text[], most integer[]) OWNER TO owner;

--
-- Name: _private_return_jobs(text, bigint[], bigint, text, boolean); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker._private_return_jobs(worker_id text, job_ids bigint[], recovery_delay_ms bigint DEFAULT NULL::bigint, recovery_error text DEFAULT NULL::text, update_recovery_metadata boolean DEFAULT false) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
    PERFORM 1 FROM graphile_worker._private_jobs AS jobs
    WHERE jobs.id = ANY(job_ids) AND jobs.locked_by = worker_id
    ORDER BY jobs.id
    FOR UPDATE;

    WITH returned AS (
        UPDATE graphile_worker._private_jobs AS jobs
        SET
            attempts = CASE WHEN EXISTS (
                SELECT 1 FROM graphile_worker._private_job_retirements AS retired
                WHERE retired.id = jobs.id
            ) THEN jobs.attempts ELSE GREATEST(0, jobs.attempts - 1) END,
            locked_by = NULL,
            locked_at = NULL,
            run_at = CASE WHEN update_recovery_metadata AND recovery_delay_ms IS NOT NULL
                THEN GREATEST(jobs.run_at, now() + recovery_delay_ms * interval '1 millisecond')
                ELSE jobs.run_at END,
            last_error = CASE WHEN update_recovery_metadata
                THEN COALESCE(recovery_error, jobs.last_error) ELSE jobs.last_error END,
            updated_at = CASE WHEN update_recovery_metadata THEN now() ELSE jobs.updated_at END
        WHERE jobs.id = ANY(job_ids) AND jobs.locked_by = worker_id
        RETURNING jobs.job_queue_id
    )
    UPDATE graphile_worker._private_job_queues AS queues
    SET locked_by = NULL, locked_at = NULL
    FROM returned
    WHERE queues.id = returned.job_queue_id AND queues.locked_by = worker_id;
END;
$$;


ALTER FUNCTION graphile_worker._private_return_jobs(worker_id text, job_ids bigint[], recovery_delay_ms bigint, recovery_error text, update_recovery_metadata boolean) OWNER TO owner;

--
-- Name: _private_jobs; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker._private_jobs (
    id bigint CONSTRAINT jobs_id_not_null1 NOT NULL,
    job_queue_id integer,
    task_id integer CONSTRAINT jobs_task_id_not_null NOT NULL,
    payload json DEFAULT '{}'::json CONSTRAINT jobs_payload_not_null1 NOT NULL,
    priority smallint DEFAULT 0 CONSTRAINT jobs_priority_not_null1 NOT NULL,
    run_at timestamp with time zone DEFAULT now() CONSTRAINT jobs_run_at_not_null1 NOT NULL,
    attempts smallint DEFAULT 0 CONSTRAINT jobs_attempts_not_null1 NOT NULL,
    max_attempts smallint DEFAULT 25 CONSTRAINT jobs_max_attempts_not_null1 NOT NULL,
    last_error text,
    created_at timestamp with time zone DEFAULT now() CONSTRAINT jobs_created_at_not_null1 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() CONSTRAINT jobs_updated_at_not_null1 NOT NULL,
    key text,
    locked_at timestamp with time zone,
    locked_by text,
    revision integer DEFAULT 0 CONSTRAINT jobs_revision_not_null1 NOT NULL,
    flags jsonb,
    is_available boolean GENERATED ALWAYS AS (((locked_at IS NULL) AND (attempts < max_attempts))) STORED CONSTRAINT jobs_is_available_not_null NOT NULL,
    CONSTRAINT jobs_key_check CHECK (((length(key) > 0) AND (length(key) <= 512))),
    CONSTRAINT jobs_max_attempts_check CHECK ((max_attempts >= 1))
);


ALTER TABLE graphile_worker._private_jobs OWNER TO owner;

--
-- Name: add_job(text, json, text, timestamp with time zone, integer, text, integer, text[], text); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.add_job(identifier text, payload json DEFAULT NULL::json, queue_name text DEFAULT NULL::text, run_at timestamp with time zone DEFAULT NULL::timestamp with time zone, max_attempts integer DEFAULT NULL::integer, job_key text DEFAULT NULL::text, priority integer DEFAULT NULL::integer, flags text[] DEFAULT NULL::text[], job_key_mode text DEFAULT 'replace'::text) RETURNS graphile_worker._private_jobs
    LANGUAGE plpgsql
    AS $$
declare
    v_job graphile_worker._private_jobs;
begin
    if (job_key is null or job_key_mode is null or job_key_mode in ('replace', 'preserve_run_at')) then
        select * into v_job
        from graphile_worker.add_jobs(
            ARRAY[(
                identifier,
                payload,
                queue_name,
                run_at,
                max_attempts::smallint,
                job_key,
                priority::smallint,
                flags
            )::graphile_worker.job_spec],
            (job_key_mode = 'preserve_run_at')
        )
        limit 1;

        if v_job.id is null then
            raise exception 'Unable to schedule job for key "%"', coalesce(job_key, '<null>') using errcode = 'GWNOR';
        end if;

        return v_job;
    elsif job_key_mode = 'unsafe_dedupe' then
        insert into graphile_worker._private_tasks as tasks (identifier)
        select add_job.identifier
        where not exists (
            select 1 from graphile_worker._private_tasks as existing
            where existing.identifier = add_job.identifier
        )
        on conflict do nothing;

        if queue_name is not null then
            insert into graphile_worker._private_job_queues as job_queues (queue_name)
            select add_job.queue_name
            where not exists (
                select 1 from graphile_worker._private_job_queues as existing
                where existing.queue_name = add_job.queue_name
            )
            on conflict do nothing;
        end if;

        insert into graphile_worker._private_jobs as jobs (
            job_queue_id,
            task_id,
            payload,
            run_at,
            max_attempts,
            key,
            priority,
            flags
        )
        select
            job_queues.id,
            tasks.id,
            coalesce(payload, '{}'::json),
            coalesce(run_at, now()),
            coalesce(max_attempts::smallint, 25::smallint),
            job_key,
            coalesce(priority::smallint, 0::smallint),
            (
                select jsonb_object_agg(flag, true)
                from unnest(flags) as item(flag)
            )
        from graphile_worker._private_tasks as tasks
        left join graphile_worker._private_job_queues as job_queues
        on job_queues.queue_name = add_job.queue_name
        where tasks.identifier = add_job.identifier
        on conflict (key)
        do update set
            revision = jobs.revision + 1,
            updated_at = now()
        returning *
        into v_job;

        if v_job.revision = 0 then
            perform pg_notify('jobs:insert', '{"r":' || random()::text || ',"count":1}');
        end if;

        return v_job;
    else
        raise exception 'Invalid job_key_mode value, expected ''replace'', ''preserve_run_at'' or ''unsafe_dedupe''.' using errcode = 'GWBKM';
    end if;
end;
$$;


ALTER FUNCTION graphile_worker.add_job(identifier text, payload json, queue_name text, run_at timestamp with time zone, max_attempts integer, job_key text, priority integer, flags text[], job_key_mode text) OWNER TO owner;

--
-- Name: add_jobs(graphile_worker.job_spec[], boolean); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.add_jobs(specs graphile_worker.job_spec[], job_key_preserve_run_at boolean DEFAULT false) RETURNS SETOF graphile_worker._private_jobs
    LANGUAGE plpgsql
    AS $$
declare
    locked_key text;
begin
    for locked_key in
        select distinct spec.job_key
        from unnest(specs) spec
        where spec.job_key is not null
        order by spec.job_key
    loop
        perform pg_advisory_xact_lock(hashtext(locked_key));
    end loop;

    perform 1
    from graphile_worker._private_jobs as jobs
    where jobs.key = any(
        array(
            select distinct spec.job_key
            from unnest(specs) spec
            where spec.job_key is not null
        )
    )
    for update;

    insert into graphile_worker._private_tasks as tasks (identifier)
    select distinct spec.identifier
    from unnest(specs) spec
    where not exists (
        select 1 from graphile_worker._private_tasks as existing
        where existing.identifier = spec.identifier
    )
    on conflict do nothing;

    insert into graphile_worker._private_job_queues as job_queues (queue_name)
    select distinct spec.queue_name
    from unnest(specs) spec
    where spec.queue_name is not null
    and not exists (
        select 1 from graphile_worker._private_job_queues as existing
        where existing.queue_name = spec.queue_name
    )
    on conflict do nothing;

    with retired as (
        update graphile_worker._private_jobs as jobs
        set
            key = null,
            attempts = jobs.max_attempts,
            updated_at = now()
        from unnest(specs) spec
        where spec.job_key is not null
        and jobs.key = spec.job_key
        and is_available is not true
        returning jobs.id
    )
    insert into graphile_worker._private_job_retirements(id)
    select id from retired
    on conflict do nothing;

    perform pg_notify('jobs:insert', '{"r":' || random()::text || ',"count":' || array_length(specs, 1)::text || '}');

    return query insert into graphile_worker._private_jobs as jobs (
        job_queue_id,
        task_id,
        payload,
        run_at,
        max_attempts,
        key,
        priority,
        flags
    )
        select
            job_queues.id,
            tasks.id,
            coalesce(spec.payload, '{}'::json),
            coalesce(spec.run_at, now()),
            coalesce(spec.max_attempts, 25),
            spec.job_key,
            coalesce(spec.priority, 0),
            (
                select jsonb_object_agg(flag, true)
                from unnest(spec.flags) as item(flag)
            )
        from unnest(specs) spec
        inner join graphile_worker._private_tasks as tasks
        on tasks.identifier = spec.identifier
        left join graphile_worker._private_job_queues as job_queues
        on job_queues.queue_name = spec.queue_name
    on conflict (key) do update set
        job_queue_id = excluded.job_queue_id,
        task_id = excluded.task_id,
        payload =
            case
            when json_typeof(jobs.payload) = 'array' and json_typeof(excluded.payload) = 'array' then
                (jobs.payload::jsonb || excluded.payload::jsonb)::json
            else
                excluded.payload
            end,
        max_attempts = excluded.max_attempts,
        run_at = (case
            when job_key_preserve_run_at is true and jobs.attempts = 0 then jobs.run_at
            else excluded.run_at
        end),
        priority = excluded.priority,
        revision = jobs.revision + 1,
        flags = excluded.flags,
        attempts = 0,
        last_error = null,
        updated_at = now()
    where jobs.locked_at is null
    returning *;
end;
$$;


ALTER FUNCTION graphile_worker.add_jobs(specs graphile_worker.job_spec[], job_key_preserve_run_at boolean) OWNER TO owner;

--
-- Name: complete_jobs(bigint[]); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.complete_jobs(job_ids bigint[]) RETURNS SETOF graphile_worker._private_jobs
    LANGUAGE sql
    AS $$
    delete from graphile_worker._private_jobs as jobs
        where id = any(job_ids)
        and (
            locked_at is null
        or
            locked_at < now() - interval '4 hours'
        )
        returning *;
$$;


ALTER FUNCTION graphile_worker.complete_jobs(job_ids bigint[]) OWNER TO owner;

--
-- Name: delete_stale_workers(text[]); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.delete_stale_workers(worker_ids text[]) RETURNS void
    LANGUAGE sql
    AS $$
    DELETE FROM graphile_worker._private_workers AS workers
    WHERE workers.id = ANY(worker_ids);
$$;


ALTER FUNCTION graphile_worker.delete_stale_workers(worker_ids text[]) OWNER TO owner;

--
-- Name: force_unlock_workers(text[]); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.force_unlock_workers(worker_ids text[]) RETURNS void
    LANGUAGE sql
    AS $$
        update graphile_worker._private_jobs as jobs
        set locked_at = null, locked_by = null
        where locked_by = any(worker_ids);
        update graphile_worker._private_job_queues as job_queues
        set locked_at = null, locked_by = null
        where locked_by = any(worker_ids);
$$;


ALTER FUNCTION graphile_worker.force_unlock_workers(worker_ids text[]) OWNER TO owner;

--
-- Name: list_orphan_locked_workers(interval); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.list_orphan_locked_workers(stale_threshold interval) RETURNS TABLE(worker_id text)
    LANGUAGE sql
    AS $$
    SELECT DISTINCT locks.locked_by AS worker_id
    FROM (
        SELECT jobs.locked_by, jobs.locked_at
        FROM graphile_worker._private_jobs AS jobs
        WHERE jobs.locked_by IS NOT NULL
        UNION ALL
        SELECT job_queues.locked_by, job_queues.locked_at
        FROM graphile_worker._private_job_queues AS job_queues
        WHERE job_queues.locked_by IS NOT NULL
    ) AS locks
    WHERE locks.locked_at < now() - stale_threshold
    AND NOT EXISTS (
        SELECT 1
        FROM graphile_worker._private_workers AS workers
        WHERE workers.id = locks.locked_by
    );
$$;


ALTER FUNCTION graphile_worker.list_orphan_locked_workers(stale_threshold interval) OWNER TO owner;

--
-- Name: list_stale_workers(interval); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.list_stale_workers(stale_threshold interval) RETURNS TABLE(worker_id text)
    LANGUAGE sql
    AS $$
    SELECT workers.id AS worker_id
    FROM graphile_worker._private_workers AS workers
    WHERE workers.last_heartbeat_at < now() - stale_threshold;
$$;


ALTER FUNCTION graphile_worker.list_stale_workers(stale_threshold interval) OWNER TO owner;

--
-- Name: permanently_fail_jobs(bigint[], text); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.permanently_fail_jobs(job_ids bigint[], error_message text DEFAULT NULL::text) RETURNS SETOF graphile_worker._private_jobs
    LANGUAGE sql
    AS $$
    WITH retired AS (
    UPDATE graphile_worker._private_jobs AS jobs
    SET
        last_error = COALESCE(error_message, 'Manually marked as failed'),
        attempts = max_attempts,
        updated_at = now()
    WHERE id = ANY(job_ids)
    AND (
        locked_at IS NULL
    OR
        locked_at < NOW() - interval '4 hours'
    )
    RETURNING *
    ), marked AS (
        INSERT INTO graphile_worker._private_job_retirements(id)
        SELECT id FROM retired
        ON CONFLICT DO NOTHING
    )
    SELECT * FROM retired;
$$;


ALTER FUNCTION graphile_worker.permanently_fail_jobs(job_ids bigint[], error_message text) OWNER TO owner;

--
-- Name: recover_dead_worker_jobs(text[], interval); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.recover_dead_worker_jobs(worker_ids text[], recovery_delay interval DEFAULT '00:00:00'::interval) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    recovered_count integer := 0;
BEGIN
    -- Take row locks before the statement that reads retirement markers.
    PERFORM 1 FROM graphile_worker._private_jobs AS jobs
    WHERE jobs.locked_by = ANY(worker_ids)
    ORDER BY jobs.id
    FOR UPDATE;

    WITH j AS (
        UPDATE graphile_worker._private_jobs AS jobs
        SET
            attempts = CASE WHEN EXISTS (
                SELECT 1 FROM graphile_worker._private_job_retirements AS retired
                WHERE retired.id = jobs.id
            ) THEN jobs.attempts
                ELSE GREATEST(0, jobs.attempts - 1) END,
            locked_by = NULL,
            locked_at = NULL,
            run_at = GREATEST(jobs.run_at, now() + recovery_delay),
            last_error = 'Job recovered after worker interruption',
            updated_at = now()
        WHERE jobs.locked_by = ANY(worker_ids)
        RETURNING jobs.job_queue_id
    )
    SELECT COUNT(*) INTO recovered_count FROM j;

    UPDATE graphile_worker._private_job_queues AS job_queues
    SET locked_by = NULL, locked_at = NULL
    WHERE job_queues.locked_by = ANY(worker_ids);

    RETURN recovered_count;
END;
$$;


ALTER FUNCTION graphile_worker.recover_dead_worker_jobs(worker_ids text[], recovery_delay interval) OWNER TO owner;

--
-- Name: remove_job(text); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.remove_job(job_key text) RETURNS graphile_worker._private_jobs
    LANGUAGE plpgsql STRICT
    AS $$
declare
    v_job graphile_worker._private_jobs;
begin
    -- Delete job if not locked
    DELETE FROM graphile_worker._private_jobs AS jobs
    WHERE key = job_key
    AND (
        locked_at IS NULL
    OR
        locked_at < NOW() - interval '4 hours'
    )
    RETURNING * INTO v_job;
    IF NOT (v_job IS NULL) THEN
        RETURN v_job;
    END IF;
    -- Otherwise prevent job from retrying, and clear the key
    UPDATE graphile_worker._private_jobs AS jobs
    SET
        key = NULL,
        attempts = jobs.max_attempts,
        updated_at = now()
    WHERE key = job_key
    RETURNING * INTO v_job;
    IF v_job.id IS NOT NULL THEN
        INSERT INTO graphile_worker._private_job_retirements(id)
        VALUES (v_job.id) ON CONFLICT DO NOTHING;
    END IF;
    RETURN v_job;
end;
$$;


ALTER FUNCTION graphile_worker.remove_job(job_key text) OWNER TO owner;

--
-- Name: reschedule_jobs(bigint[], timestamp with time zone, integer, integer, integer); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.reschedule_jobs(job_ids bigint[], run_at timestamp with time zone DEFAULT NULL::timestamp with time zone, priority integer DEFAULT NULL::integer, attempts integer DEFAULT NULL::integer, max_attempts integer DEFAULT NULL::integer) RETURNS SETOF graphile_worker._private_jobs
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- Explicit revival must see and clear a concurrently committed retirement.
    PERFORM 1 FROM graphile_worker._private_jobs AS jobs
    WHERE jobs.id = ANY(job_ids)
    AND (jobs.locked_at IS NULL OR jobs.locked_at < now() - interval '4 hours')
    ORDER BY jobs.id
    FOR UPDATE;

    RETURN QUERY WITH updated AS (
    UPDATE graphile_worker._private_jobs AS jobs
    SET
        run_at = COALESCE(reschedule_jobs.run_at, jobs.run_at),
        priority = COALESCE(reschedule_jobs.priority::smallint, jobs.priority),
        attempts = COALESCE(reschedule_jobs.attempts::smallint, jobs.attempts),
        max_attempts = COALESCE(reschedule_jobs.max_attempts::smallint, jobs.max_attempts),
        updated_at = now()
    WHERE id = ANY(job_ids)
    AND (
        locked_at IS NULL
    OR
        locked_at < NOW() - interval '4 hours'
    )
    RETURNING *
    ), cleared AS (
        DELETE FROM graphile_worker._private_job_retirements AS retired
        USING updated
        WHERE retired.id = updated.id
    )
    SELECT * FROM updated;
END;
$$;


ALTER FUNCTION graphile_worker.reschedule_jobs(job_ids bigint[], run_at timestamp with time zone, priority integer, attempts integer, max_attempts integer) OWNER TO owner;

--
-- Name: worker_deregister(text); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.worker_deregister(worker_id text) RETURNS void
    LANGUAGE sql
    AS $$
    DELETE FROM graphile_worker._private_workers
    WHERE id = worker_deregister.worker_id;
$$;


ALTER FUNCTION graphile_worker.worker_deregister(worker_id text) OWNER TO owner;

--
-- Name: worker_heartbeat(text, json); Type: FUNCTION; Schema: graphile_worker; Owner: owner
--

CREATE FUNCTION graphile_worker.worker_heartbeat(worker_id text, metadata json DEFAULT NULL::json) RETURNS void
    LANGUAGE sql
    AS $$
    INSERT INTO graphile_worker._private_workers AS workers (id, last_heartbeat_at, metadata)
    VALUES (worker_heartbeat.worker_id, now(), metadata::jsonb)
    ON CONFLICT (id) DO UPDATE
    SET
        last_heartbeat_at = now(),
        metadata = COALESCE(EXCLUDED.metadata, workers.metadata);
$$;


ALTER FUNCTION graphile_worker.worker_heartbeat(worker_id text, metadata json) OWNER TO owner;

--
-- Name: admit(text, text, uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.admit(kind text, credential text, org uuid) RETURNS identity.caller
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    hash constant text := rtrim(
        translate(encode(sha256(convert_to(credential, 'UTF8')), 'base64'), '+/', '-_'), '='
    );
    sign_in record;
    caller identity.caller;
begin
    if kind = 'key' then
        return identity.let_in(identity.look_at_credential((
            select key.id
            from better_auth.apikey as issued
            join auth.keys as key on key.library_key_id = issued.id
            where issued.key = hash
        ), org));
    elsif kind = 'token' then
        return identity.let_in(identity.look_at_credential((
            select token."referenceId"::uuid
            from better_auth."oauthAccessToken" as token
            where token.token = hash and token."expiresAt" > now() and token.revoked is null
        ), org));
    elsif kind is distinct from 'sign_in' then
        raise 'There is no kind of credential named %.', kind;
    end if;

    select
        session.id, session."userId", session."createdAt",
        session."secondFactorAt" is null and (
            account."twoFactorEnabled" is true
            or exists (
                select from better_auth.organization
                where organization.id = org and organization."requireSecondFactor"
            )
        ) as lacks_second_factor
    into sign_in
    from better_auth.session
    join better_auth."user" as account on account.id = session."userId"
    where session.token = credential and session."expiresAt" > now();
    if not found then
        caller.refused_because := 'credential_unknown';
        return identity.let_in(caller);
    end if;
    caller := identity.look_at_person(sign_in."userId", org);
    caller.credential_id := sign_in.id;
    caller.signed_in_at := sign_in."createdAt";
    if caller.refused_because is null and sign_in.lacks_second_factor then
        caller.refused_because := 'second_factor_missing';
    end if;
    return identity.let_in(caller);
end
$$;


ALTER FUNCTION identity.admit(kind text, credential text, org uuid) OWNER TO owner;

--
-- Name: admit_again(uuid, uuid, uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.admit_again(caller_id uuid, credential_id uuid, org uuid) RETURNS identity.caller
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller identity.caller;
begin
    if exists (
        select from identity.all_accounts as account
        where account.id = admit_again.caller_id and account.kind = 'person'
    ) then
        return identity.let_in(identity.look_at_person(admit_again.caller_id, org));
    end if;
    caller := identity.look_at_credential(admit_again.credential_id, org);
    if caller.caller_id is distinct from admit_again.caller_id then
        caller.refused_because := 'credential_unknown';
    end if;
    return identity.let_in(caller);
end
$$;


ALTER FUNCTION identity.admit_again(caller_id uuid, credential_id uuid, org uuid) OWNER TO owner;

--
-- Name: agent_rights(uuid, uuid[]); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.agent_rights(org uuid, agents uuid[]) RETURNS TABLE(agent_id uuid, parent_id uuid, parents uuid[], sponsors uuid[], refused_because text, allowed_privileges text[], privileges text[])
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    SET plan_cache_mode TO 'force_generic_plan'
    AS $$
    with recursive
    -- Each agent by itself.
    place as materialized (
        select
            place.agent_id, agent.parent_id, place.person_id, place.children_ceiling,
            case
                when place.removed_as is not null or member.user_id is null then 'removed'
                when exists (
                    select from auth.agent_suspensions as suspension
                    where suspension.org_id = org and suspension.agent_id = place.agent_id
                ) then 'suspended'
                else member.refused_because
            end as refused_because,
            array(
                (
                    select unnest(member.privileges)
                    union
                    select extra.privilege
                    from auth.agent_privileges as extra
                    where extra.org_id = org and extra.agent_id = place.agent_id
                )
                except
                (
                    select taken.privilege
                    from auth.agent_restrictions as taken
                    where taken.org_id = org and taken.agent_id = place.agent_id
                    union
                    select 'agents.add' where not place.may_create_children
                )
            ) as privileges
        from auth.agent_places as place
        join auth.agents as agent on agent.id = place.agent_id
        left join identity.all_members as member
            on member.org_id = org and member.user_id = place.agent_id
        where place.org_id = org and place.agent_id = any(agents)
    ),
    -- The people the agents depend on, as far as they are not refused themselves.
    person as materialized (
        select member.user_id, member.privileges
        from identity.all_members as member
        where member.org_id = org and member.kind = 'person' and member.refused_because is null
            and member.user_id in (
                select sponsor.person_id
                from auth.agent_sponsors as sponsor
                where sponsor.org_id = org and sponsor.agent_id = any(agents)
                union all
                select place.person_id from place
            )
    ),
    sponsored as materialized (
        select
            sponsor.agent_id,
            array_agg(distinct sponsor.person_id) as sponsors,
            bool_or(person.user_id is not null) as one_stands,
            array_agg(distinct privilege) as privileges
        from auth.agent_sponsors as sponsor
        left join person on person.user_id = sponsor.person_id
        left join lateral unnest(person.privileges) as privilege on true
        where sponsor.org_id = org and sponsor.agent_id = any(agents)
            and sponsor.accepted_at is not null
        group by sponsor.agent_id
    ),
    line as (
        select
            place.agent_id, place.parent_id, '{}'::uuid[] as parents,
            coalesce(sponsored.sponsors, '{}') as sponsors,
            coalesce(
                place.refused_because,
                case when sponsored.one_stands is not true then 'without_sponsor' end
            ) as refused_because,
            place.privileges as allowed_privileges,
            array(
                select unnest(place.privileges) intersect select unnest(sponsored.privileges)
            ) as privileges,
            place.children_ceiling
        from place
        left join sponsored on sponsored.agent_id = place.agent_id
        where place.parent_id is null
        union all
        select
            place.agent_id, place.parent_id, line.agent_id || line.parents, line.sponsors,
            coalesce(
                place.refused_because,
                case
                    when line.refused_because is not null then 'parent_refused'
                    when person.user_id is null then 'without_person_behind'
                end
            ),
            allowed.privileges,
            array(
                select unnest(allowed.privileges)
                intersect select unnest(line.privileges)
                intersect select unnest(person.privileges)
            ),
            place.children_ceiling
        from line
        join place on place.parent_id = line.agent_id
        cross join lateral (
            select array(
                select unnest(place.privileges)
                intersect select unnest(line.allowed_privileges)
                intersect select unnest(
                    case
                        when line.children_ceiling is null then line.allowed_privileges
                        else array(
                            select jsonb_array_elements_text(line.children_ceiling -> 'privileges')
                        )
                    end
                )
            ) as privileges
        ) as allowed
        left join person on person.user_id = place.person_id
    )
    select
        agent_id, parent_id, parents, sponsors, refused_because, allowed_privileges, privileges
    from line
$$;


ALTER FUNCTION identity.agent_rights(org uuid, agents uuid[]) OWNER TO owner;

--
-- Name: block_product(text, boolean); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.block_product(client text, blocked boolean) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    was_on_list boolean;
begin
    if blocked is null then
        raise null_value_not_allowed using message = 'Is the product blocked or allowed?';
    elsif blocked then
        delete from auth.products where products.client = block_product.client;
        was_on_list := found;
    else
        insert into auth.products (client) values (block_product.client) on conflict do nothing;
    end if;
    update better_auth."oauthClient" set disabled = blocked
    where "clientId" = block_product.client;
    if blocked and not found and not was_on_list then
        raise no_data_found using message = 'No product has this address.';
    end if;
end
$$;


ALTER FUNCTION identity.block_product(client text, blocked boolean) OWNER TO owner;

--
-- Name: caller(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.caller() RETURNS identity.caller
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select *
    from jsonb_populate_record(
        null::identity.caller, nullif(current_setting('app.caller', true), '')::jsonb
    )
$$;


ALTER FUNCTION identity.caller() OWNER TO owner;

--
-- Name: check_giving(text, uuid, text[], text[]); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.check_giving(act text, target uuid, roles text[] DEFAULT '{}'::text[], privileges text[] DEFAULT '{}'::text[]) RETURNS void
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
    target_kind text;
    -- What the target may do already, and what it might with the caller's help.
    held text[];
    allowed text[];
    given text[];
begin
    if (act in ('give', 'use', 'stand_for')) is not true then
        raise 'There is no act of giving named %.', act;
    end if;
    if caller.org_id is null then
        perform identity.refuse('without_org');
    end if;
    -- A controller has the key issued that it ordered for a session, and gives nothing else.
    if caller.principal = 'connection' then
        if act <> 'use' or not exists (
            select from auth.keys as key
            where key.org_id = caller.org_id and key.agent_id = target and key.kind = 'session'
                and key.ordered_with = caller.credential_id
                and key.library_key_id is null and key.withdrawn_at is null
        ) then
            perform identity.refuse('gives_more');
        end if;
        return;
    end if;
    -- A name nobody knows would count as harmless here, and may mean more elsewhere: several roles
    -- in one text, for example.
    if exists (
        select unnest(check_giving.roles)
        except
        select role.name from identity.all_roles as role
        where role.org_id is null or role.org_id = caller.org_id
    ) then
        perform identity.refuse('role_unknown');
    end if;

    if target is not null then
        select member.kind, member.privileges, member.allowed_privileges
        into target_kind, held, allowed
        from identity.rights_of(caller.org_id, target) as member;
        if not found then
            perform identity.refuse('not_a_member');
        end if;
    end if;
    if act = 'stand_for' and caller.principal <> 'person' then
        perform identity.refuse('not_a_person');
    elsif act <> 'give' and target_kind is distinct from 'agent' then
        perform identity.refuse('not_an_agent');
    elsif act <> 'stand_for' and target_kind = 'agent' and not identity.may_manage(target) then
        perform identity.refuse('not_manager');
    end if;

    if act = 'give' then
        given := identity.privileges_of(roles, caller.org_id) || check_giving.privileges;
        -- A role brings its tools. A child gets none that its parent lacks.
        if target_kind = 'agent' and caller.caller_id <> all(identity.line_of(target)) and exists (
            select from auth.tool_grants as brought
            where brought.org_id = caller.org_id and brought.role = any(check_giving.roles)
                and not identity.may_give_tool(brought.tool)
                and not identity.has_tool(caller.org_id, target, brought.tool)
        ) then
            perform identity.refuse('gives_more');
        end if;
        -- Whoever manages an agent may always take from it and remove it.
        if (target_kind = 'person' or given <> '{}') and not held <@ caller.privileges then
            perform identity.refuse('stronger');
        end if;
        perform identity.refuse(identity.giving_refused_because(given));
    else
        -- The person behind the caller stands behind the agent or its key.
        given := array(
            select unnest(case act when 'use' then held else allowed end)
            intersect select unnest(behind.privileges)
            from identity.rights_of(caller.org_id, caller.person_behind) as behind
        );
        if identity.is_sensitive(given) and not identity.may('privileges.grant') then
            perform identity.refuse('gives_sensitive');
        end if;
        -- What the agent has from others is not given here, but asks for the sign-in as well.
        if identity.is_sensitive(held || given) and not identity.signed_in_recently() then
            perform identity.refuse('sign_in_too_old');
        end if;
    end if;
end
$$;


ALTER FUNCTION identity.check_giving(act text, target uuid, roles text[], privileges text[]) OWNER TO owner;

--
-- Name: check_resuming(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.check_resuming() RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
begin
    if caller.org_id is null or caller.principal <> 'person' or not identity.may('orgs.stop') then
        perform identity.refuse('not_allowed');
    end if;
end
$$;


ALTER FUNCTION identity.check_resuming() OWNER TO owner;

--
-- Name: check_row_gives(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.check_row_gives() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    perform identity.check_giving(tg_argv[0], new.agent_id);
    return new;
end
$$;


ALTER FUNCTION identity.check_row_gives() OWNER TO owner;

--
-- Name: close_account(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.close_account() RETURNS uuid[]
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
    only_owner_of uuid[];
begin
    if caller.org_id is not null or caller.principal is distinct from 'person' then
        perform identity.refuse('not_allowed');
    end if;
    -- Of two owners who close their accounts at once, one stays.
    perform auth.lock_memberships();
    only_owner_of := array(
        select mine."organizationId"
        from better_auth.member as mine
        where mine."userId" = caller.caller_id
            and 'owner' = any(string_to_array(mine.role, ','))
            and not exists (
                select from identity.all_members as other
                where other.org_id = mine."organizationId" and other.user_id <> caller.caller_id
                    and 'owner' = any(other.roles) and other.refused_because is null
            )
    );
    if only_owner_of = '{}' then
        insert into auth.account_closings (person_id) values (caller.caller_id);
        perform audit.record('users.erase_personal_data', 200, '[]');
    end if;
    return only_owner_of;
end
$$;


ALTER FUNCTION identity.close_account() OWNER TO owner;

--
-- Name: connect_agent(uuid, text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.connect_agent(agent uuid, client text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
    reason text;
    connection uuid;
begin
    if caller.org_id is null or caller.principal <> 'person' then
        perform identity.refuse('not_allowed');
    end if;
    perform identity.lock_org();
    if not exists (select from auth.agents as known where known.id = agent) then
        perform identity.place_agent(agent);
    elsif not exists (
        select from auth.agent_sponsors as sponsor
        where sponsor.org_id = caller.org_id and sponsor.agent_id = connect_agent.agent
            and sponsor.person_id = caller.caller_id and sponsor.accepted_at is not null
    ) then
        perform identity.refuse('not_sponsor');
    end if;
    select line.refused_because into reason
    from identity.agent_rights(caller.org_id, array[agent]) as line;
    if reason is not null then
        perform identity.refuse(reason);
    end if;
    perform identity.check_giving('use', agent);
    if not exists (
        select from auth.products as product where product.client = connect_agent.client
    ) then
        perform identity.refuse('unknown_product');
    end if;
    insert into auth.agent_connections (org_id, agent_id, person_id, client)
    values (caller.org_id, agent, caller.caller_id, connect_agent.client)
    returning id into connection;
    return connection;
end
$$;


ALTER FUNCTION identity.connect_agent(agent uuid, client text) OWNER TO owner;

--
-- Name: export_rows(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.export_rows() RETURNS TABLE(source text, data jsonb)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
    org constant uuid := caller.org_id;
    -- Empty where an organisation is set, so that each condition below holds for one of the two.
    me constant uuid := case when org is null then caller.caller_id end;
    connections constant text[] := array(
        select id::text from auth.agent_connections where org_id = org
    );
begin
    if (org is null and caller.principal is distinct from 'person')
        or (org is not null and not identity.may('orgs.export'))
    then
        perform identity.refuse('not_allowed');
    end if;
    return query
    select 'user', to_jsonb(it) from (
        select
            id, name, email, "emailVerified", image, "createdAt", "updatedAt", username,
            "displayUsername", "twoFactorEnabled", role, banned, "banReason", "banExpires",
            "stripeCustomerId", kind
        from better_auth."user" where id = me
    ) as it
    union all
    -- What the list of members shows of an account, and no more: the rest is the person's own.
    select 'user', to_jsonb(it) from (
        select account.id, account.kind, account.name, account.email, account.image
        from better_auth.member
        join better_auth."user" as account on account.id = member."userId"
        where member."organizationId" = org
    ) as it
    union all
    select 'session', to_jsonb(it) from (
        select
            id, "expiresAt", "createdAt", "updatedAt", "ipAddress", "userAgent", "userId",
            "impersonatedBy", "activeOrganizationId", "activeTeamId", "secondFactorAt",
            "secondFactorFailures"
        from better_auth.session where "userId" = me
    ) as it
    union all
    select 'account', to_jsonb(it) from (
        select
            id, "accountId", "providerId", "userId", "accessTokenExpiresAt",
            "refreshTokenExpiresAt", scope, "createdAt", "updatedAt"
        from better_auth.account where "userId" = me
    ) as it
    union all
    select 'passkey', to_jsonb(it) from (
        select
            id, name, "publicKey", "userId", "credentialID", counter, "deviceType", "backedUp",
            transports, "createdAt", aaguid
        from better_auth.passkey where "userId" = me
    ) as it
    union all
    select 'twoFactor', to_jsonb(it) from (
        select id, "userId", verified, "failedVerificationCount", "lockedUntil"
        from better_auth."twoFactor" where "userId" = me
    ) as it
    union all
    select 'organization', to_jsonb(it) from (
        select
            id, name, slug, logo, "createdAt", metadata, "requireSecondFactor", "stripeCustomerId"
        from better_auth.organization where id = org
    ) as it
    union all
    select 'organizationRole', to_jsonb(it) from (
        select id, "organizationId", role, permission, "createdAt", "updatedAt"
        from better_auth."organizationRole" where "organizationId" = org
    ) as it
    union all
    select 'team', to_jsonb(it) from (
        select id, name, "memberCount", "organizationId", "createdAt", "updatedAt"
        from better_auth.team where "organizationId" = org
    ) as it
    union all
    select 'teamMember', to_jsonb(it) from (
        select id, "teamId", "userId", "createdAt"
        from better_auth."teamMember"
        where "userId" = me
            or "teamId" in (select team.id from better_auth.team where "organizationId" = org)
    ) as it
    union all
    select 'member', to_jsonb(it) from (
        select id, "organizationId", "userId", role, "createdAt", "deletedInDirectory"
        from better_auth.member where "organizationId" = org or "userId" = me
    ) as it
    union all
    -- Of a person, those they sent and those sent to them. The ID lets whoever has it accept, so an
    -- address that is only claimed does not count.
    select 'invitation', to_jsonb(it) from (
        select
            id, "organizationId", email, role, "teamId", status, "expiresAt", "createdAt",
            "inviterId", "sentAt"
        from better_auth.invitation
        where "organizationId" = org or "inviterId" = me
            or email = (
                select account.email from better_auth."user" as account
                where id = me and account."emailVerified"
            )
    ) as it
    union all
    select 'apikey', to_jsonb(it) from (
        select
            id, "configId", name, start, "referenceId", prefix, "refillInterval", "refillAmount",
            "lastRefillAt", enabled, "rateLimitEnabled", "rateLimitTimeWindow", "rateLimitMax",
            "requestCount", remaining, "lastRequest", "expiresAt", "createdAt", "updatedAt",
            permissions, metadata
        from better_auth.apikey
        where id in (select library_key_id from auth.keys where org_id = org)
    ) as it
    union all
    select 'ssoProvider', to_jsonb(it) from (
        select id, issuer, "userId", "providerId", "organizationId", domain, "domainVerified"
        from better_auth."ssoProvider" where "organizationId" = org::text
    ) as it
    union all
    select 'scimManagedConnection', to_jsonb(it) from (
        select
            id, "creationRequestId", "connectionId", "provisioningDomainId", status, revision,
            "createdAt", "createdBy", "decommissionStartedAt", "decommissionStartedBy",
            "decommissionedAt", "decommissionedBy"
        from better_auth."scimManagedConnection" where "provisioningDomainId" = org::text
    ) as it
    union all
    select 'scimManagedCredential', to_jsonb(it) from (
        select
            id, "connectionRecordId", "credentialId", "hashVersion", status, "serializedScopes",
            "expiresAt", "createdAt", "createdBy", "lastUsedAt", "revokedAt", "revokedBy",
            "decommissionedAt"
        from better_auth."scimManagedCredential"
        where "connectionRecordId" in (
            select directory.id from better_auth."scimManagedConnection" as directory
            where "provisioningDomainId" = org::text
        )
    ) as it
    union all
    select 'scimManagedConnectionEvent', to_jsonb(it) from (
        select id, "connectionRecordId", sequence, type, "actorId", "credentialId", "createdAt"
        from better_auth."scimManagedConnectionEvent"
        where "connectionRecordId" in (
            select directory.id from better_auth."scimManagedConnection" as directory
            where "provisioningDomainId" = org::text
        )
    ) as it
    union all
    select 'scimConnectionBinding', to_jsonb(it) from (
        select
            id, "connectionId", "provisioningDomainId", "createdAt", "decommissionedAt",
            "decommissionStatus", "decommissionCursorUserId", "decommissionReconciledUserCount",
            "decommissionBatchCount", "decommissionRevision", "decommissionCompletedAt",
            "decommissionLeaseId", "decommissionLeaseExpiresAt"
        from better_auth."scimConnectionBinding" where "provisioningDomainId" = org::text
    ) as it
    union all
    select 'scimIdentityTombstone', to_jsonb(it) from (
        select
            id, "connectionId", "provisioningDomainId", "externalId", "userId", profile, "deletedAt"
        from better_auth."scimIdentityTombstone"
        where "provisioningDomainId" = org::text or "userId" = me
    ) as it
    union all
    select 'scimSubject', to_jsonb(it) from (
        select id, "userId", "profileSourceId", revision, "createdAt", "updatedAt"
        from better_auth."scimSubject" where "userId" = me
    ) as it
    union all
    select 'scimUser', to_jsonb(it) from (
        select
            id, "connectionId", "provisioningDomainId", "userId", "userName", "primaryEmail",
            "displayName", "formattedName", "givenName", "familyName", "serializedEmails",
            "serializedAttributes", "externalId", active, "createdAt", "updatedAt"
        from better_auth."scimUser" where "provisioningDomainId" = org::text or "userId" = me
    ) as it
    union all
    select 'scimProjectionGrant', to_jsonb(it) from (
        select
            id, "connectionId", "provisioningDomainId", "scimUserId", "userId", "sourceKind",
            "sourceId", "sourceValue", role, "createdAt", "updatedAt"
        from better_auth."scimProjectionGrant"
        where "provisioningDomainId" = org::text or "userId" = me
    ) as it
    union all
    select 'scimGroup', to_jsonb(it) from (
        select
            id, "connectionId", "provisioningDomainId", revision, "displayName", "externalId",
            "createdAt", "updatedAt"
        from better_auth."scimGroup" where "provisioningDomainId" = org::text
    ) as it
    union all
    select 'scimGroupMember', to_jsonb(it) from (
        select id, "connectionId", "groupId", "scimUserId", "createdAt"
        from better_auth."scimGroupMember"
        where "scimUserId" in (
            select entry.id from better_auth."scimUser" as entry
            where "provisioningDomainId" = org::text or "userId" = me
        )
    ) as it
    union all
    -- The organisation's own address of the MCP server, which ends in its ID.
    select 'oauthResource', to_jsonb(it) from (
        select
            id, identifier, name, "accessTokenTtl", "refreshTokenTtl", "accessTokenFormat",
            "signingAlgorithm", "signingKeyId", "allowedScopes", "customClaims",
            "dpopBoundAccessTokensRequired", disabled, "createdAt", "updatedAt", "policyVersion",
            metadata
        from better_auth."oauthResource" where identifier like '%/' || org
    ) as it
    union all
    select 'oauthRefreshToken', to_jsonb(it) from (
        select
            id, "clientId", "sessionId", "userId", "referenceId", resources,
            "requestedUserInfoClaims", "expiresAt", "createdAt", revoked, "rotatedAt",
            "rotationReplayExpiresAt", "authTime", acr, amr, scopes
        from better_auth."oauthRefreshToken"
        where "referenceId" = any(connections) or "userId" = me
    ) as it
    union all
    select 'oauthAccessToken', to_jsonb(it) from (
        select
            id, "clientId", "sessionId", "userId", "referenceId", resources,
            "requestedUserInfoClaims", "refreshId", "expiresAt", "createdAt", revoked, act,
            "accessTokenClaims", scopes
        from better_auth."oauthAccessToken"
        where "referenceId" = any(connections) or "userId" = me
    ) as it
    union all
    select 'oauthConsent', to_jsonb(it) from (
        select
            id, "clientId", "userId", "referenceId", resources, "requestedUserInfoClaims", scopes,
            "createdAt", "updatedAt"
        from better_auth."oauthConsent"
        where "referenceId" = any(connections) or "userId" = me
    ) as it
    union all
    select 'deviceCode', to_jsonb(it) from (
        select
            id, "userId", "expiresAt", status, "lastPolledAt", "pollingInterval", "clientId", scope,
            resources, "oauthClientId", "referenceId", "authTime", acr, amr
        from better_auth."deviceCode" where "userId" = me::text
    ) as it
    union all
    select 'subscription', to_jsonb(it) from (
        select
            id, plan, "referenceId", "stripeCustomerId", "stripeSubscriptionId", status,
            "periodStart", "periodEnd", "trialStart", "trialEnd", "cancelAtPeriodEnd", "cancelAt",
            "canceledAt", "endedAt", seats, "billingInterval", "stripeScheduleId"
        from better_auth.subscription where "referenceId" = org::text
    ) as it;
end
$$;


ALTER FUNCTION identity.export_rows() OWNER TO owner;

--
-- Name: find_members(text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.find_members(words text) RETURNS TABLE(user_id uuid, kind text, name text, email text, roles text[])
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    with typed as (
        select distinct word
        from regexp_split_to_table(lower(words), '\s+') as part
        cross join lateral regexp_split_to_table(
            part, case when part ~ '[[:alnum:]]@' then '\s+' else '[^[:alnum:]]+' end
        ) as word
        where word <> ''
    ),
    found as (
        select
            member.user_id, member.kind, member.name, member.email, member.roles,
            row_number() over (
                partition by member.kind order by lower(member.name), member.user_id
            ) as place
        from identity.members as member
        cross join lateral (
            select
                lower(case when member.kind = 'person' then member.email else '' end) as address
        ) as known
        where exists (select from typed) and not exists (
            select from typed
            -- A space stands before each word of both, and before the address as it is written.
            where strpos(
                ' ' || regexp_replace(
                    lower(member.name) || ' ' || known.address, '[^[:alnum:]]+', ' ', 'g'
                ) || ' ' || known.address,
                ' ' || typed.word
            ) = 0
        )
    )
    select found.user_id, found.kind, found.name, found.email, found.roles
    from found where found.place <= 10
    order by found.kind, found.place
$$;


ALTER FUNCTION identity.find_members(words text) OWNER TO owner;

--
-- Name: giving_refused_because(text[]); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.giving_refused_because(privileges text[]) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select case
        when not giving_refused_because.privileges <@ coalesce(caller.privileges, '{}')
            then 'gives_more'
        when identity.is_sensitive(giving_refused_because.privileges) then
            case
                when not identity.may('privileges.grant') then 'gives_sensitive'
                when not identity.signed_in_recently() then 'sign_in_too_old'
            end
    end
    from identity.caller() as caller
$$;


ALTER FUNCTION identity.giving_refused_because(privileges text[]) OWNER TO owner;

--
-- Name: has_tool(uuid, uuid, text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.has_tool(org uuid, agent uuid, tool text) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select coalesce(bool_and(
        exists (
            select from auth.tool_grants as given
            where given.org_id = org and given.tool = has_tool.tool
                and (given.agent_id = member.user_id or given.role = any(member.roles))
        )
        and not exists (
            select from auth.agent_restrictions as taken
            where taken.org_id = org and taken.agent_id = member.user_id
                and taken.tool = has_tool.tool
        )
        and (
            place.agent_id = has_tool.agent
            or place.children_ceiling is null
            or coalesce(place.children_ceiling -> 'tools' ? has_tool.tool, false)
        )
    ), false)
    from identity.all_members as member
    join auth.agent_places as place
        on place.org_id = member.org_id and place.agent_id = member.user_id
    where member.org_id = org and member.user_id = any(identity.line_of(has_tool.agent))
$$;


ALTER FUNCTION identity.has_tool(org uuid, agent uuid, tool text) OWNER TO owner;

--
-- Name: is_sensitive(text[]); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.is_sensitive(privileges text[]) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select exists (
        select from auth.sensitive_privileges as sensitive
        where sensitive.name = any(is_sensitive.privileges)
    )
$$;


ALTER FUNCTION identity.is_sensitive(privileges text[]) OWNER TO owner;

--
-- Name: let_in(identity.caller); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.let_in(caller identity.caller) RETURNS identity.caller
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    perform set_config(
        'app.caller',
        case when caller.refused_because is null then to_jsonb(caller)::text else '' end,
        true
    );
    return caller;
end
$$;


ALTER FUNCTION identity.let_in(caller identity.caller) OWNER TO owner;

--
-- Name: lift_stop(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.lift_stop() RETURNS uuid
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select identity.check_resuming();
    select auth.lift_stop(org_id, caller_id) from identity.caller();
$$;


ALTER FUNCTION identity.lift_stop() OWNER TO owner;

--
-- Name: line_of(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.line_of(agent uuid) RETURNS uuid[]
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    with recursive line as (
        select id, parent_id from auth.agents where id = agent
        union all
        select above.id, above.parent_id
        from line join auth.agents as above on above.id = line.parent_id
    )
    select array_agg(id) from line
$$;


ALTER FUNCTION identity.line_of(agent uuid) OWNER TO owner;

--
-- Name: list_agents(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.list_agents() RETURNS TABLE(org_id uuid, agent_id uuid, name text, roles text[], parent_id uuid, level bigint, sponsors uuid[], privileges text[], stands boolean, refused_because text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select
        member.org_id, member.user_id, member.name, member.roles, agent.parent_id,
        cardinality(agent.parents) + 1, agent.sponsors, agent.privileges,
        agent.refused_because is null, agent.refused_because
    from identity.caller() as caller
    cross join lateral identity.agent_rights(
        caller.org_id,
        array(
            select place.agent_id from auth.agent_places as place where place.org_id = caller.org_id
        )
    ) as agent
    join identity.all_members as member
        on member.org_id = caller.org_id and member.user_id = agent.agent_id
$$;


ALTER FUNCTION identity.list_agents() OWNER TO owner;

--
-- Name: lock_org(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.lock_org() RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select auth.lock_org(org_id) from identity.caller()
$$;


ALTER FUNCTION identity.lock_org() OWNER TO owner;

--
-- Name: look_at_credential(uuid, uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.look_at_credential(credential_id uuid, org uuid) RETURNS identity.caller
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    held record;
    agent record;
    behind record;
    caller identity.caller;
begin
    select * into held from identity.all_credentials as known where known.id = credential_id;
    if not found then
        caller.refused_because := 'credential_unknown';
        return caller;
    end if;
    caller.caller_id := coalesce(held.agent_id, held.id);
    caller.principal := case when held.agent_id is null then 'connection' else 'agent' end;
    caller.org_id := org;
    caller.org_closed := exists (
        select from auth.org_closings as closing where closing.org_id = org
    );
    caller.on_behalf_of := '{}';
    caller.parent_agents := '{}';
    caller.credential := held.credential;
    caller.credential_id := held.id;
    caller.client := held.client;
    caller.session_id := held.session_id;
    caller.person_behind := held.person_id;
    caller.signed_in_at := held.signed_in_at;
    caller.privileges := '{}';
    caller.refused_because := case
        when not held.in_force then 'credential_ended'
        when held.org_id is distinct from org then 'other_org'
        when caller.org_closed then 'org_closed'
    end;
    if caller.refused_because is not null or held.agent_id is null then
        return caller;
    end if;

    select * into agent
    from identity.agent_rights(org, identity.line_of(held.agent_id)) as line
    where line.agent_id = held.agent_id;
    if not found then
        caller.refused_because := 'removed';
        return caller;
    end if;
    select * into behind
    from identity.all_members as member
    where member.org_id = org and member.user_id = held.person_id and member.kind = 'person';
    caller.on_behalf_of := agent.sponsors;
    caller.parent_agents := agent.parents;
    caller.privileges := array(
        select unnest(agent.privileges) intersect select unnest(behind.privileges)
    );
    caller.refused_because := coalesce(
        agent.refused_because,
        case
            when behind.user_id is null or behind.refused_because is not null
                then 'without_person_behind'
            -- A session goes on for the person who started it. Its key does not say whether they
            -- gave a second factor, so they need to have one.
            when held.credential = 'session_key' and exists (
                select from better_auth.organization
                join better_auth."user" as account on account.id = held.person_id
                where organization.id = org and organization."requireSecondFactor"
                    and account."twoFactorEnabled" is not true
                    and not exists (
                        select from better_auth.passkey where passkey."userId" = account.id
                    )
            ) then 'second_factor_missing'
        end
    );
    return caller;
end
$$;


ALTER FUNCTION identity.look_at_credential(credential_id uuid, org uuid) OWNER TO owner;

--
-- Name: look_at_person(uuid, uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.look_at_person(person uuid, org uuid) RETURNS identity.caller
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller identity.caller;
begin
    caller.caller_id := person;
    caller.principal := 'person';
    caller.org_id := org;
    caller.on_behalf_of := array[person];
    caller.parent_agents := '{}';
    caller.person_behind := person;
    if org is null then
        select account.refused_because, '{}'::text[]
        into caller.refused_because, caller.privileges
        from identity.all_accounts as account
        where account.id = person and account.kind = 'person';
    else
        select member.refused_because, member.privileges
        into caller.refused_because, caller.privileges
        from identity.all_members as member
        where member.org_id = org and member.user_id = person and member.kind = 'person';
    end if;
    if not found then
        caller.refused_because := 'not_a_member';
    end if;
    caller.org_closed := exists (
        select from auth.org_closings as closing where closing.org_id = org
    );
    -- What is closed can only be opened again.
    if caller.org_closed then
        caller.privileges := array(
            select unnest(caller.privileges) intersect select 'orgs.delete'
        );
    end if;
    return caller;
end
$$;


ALTER FUNCTION identity.look_at_person(person uuid, org uuid) OWNER TO owner;

--
-- Name: may(text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may(privilege text) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select coalesce(may.privilege = any(privileges), false) from identity.caller()
$$;


ALTER FUNCTION identity.may(privilege text) OWNER TO owner;

--
-- Name: may_act_as(text, uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may_act_as(set_as text, agent uuid) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select identity.may_manage(agent)
        and (set_as = 'sponsor' or (set_as = 'manager' and identity.may('agents.manage')))
$$;


ALTER FUNCTION identity.may_act_as(set_as text, agent uuid) OWNER TO owner;

--
-- Name: may_give_tool(text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may_give_tool(tool text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select caller.principal = 'person'
        or identity.has_tool(caller.org_id, caller.caller_id, tool)
    from identity.caller() as caller
$$;


ALTER FUNCTION identity.may_give_tool(tool text) OWNER TO owner;

--
-- Name: may_manage(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may_manage(agent uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select exists (
        select from identity.caller() as caller
        join auth.agent_places as place
            on place.org_id = caller.org_id and place.agent_id = agent
        where caller.org_closed is not true
            and agent <> caller.caller_id and agent <> all(caller.parent_agents)
            and (
                'agents.manage' = any(caller.privileges)
                or exists (
                    select from auth.agents as child
                    where child.id = agent and child.parent_id = caller.caller_id
                )
                or caller.principal = 'person' and exists (
                    select from auth.agent_sponsors as sponsor
                    join auth.agents as first
                        on first.id = sponsor.agent_id and first.parent_id is null
                    where sponsor.org_id = caller.org_id
                        and sponsor.agent_id = any(identity.line_of(agent))
                        and sponsor.person_id = caller.caller_id
                        and sponsor.accepted_at is not null
                )
            )
    )
$$;


ALTER FUNCTION identity.may_manage(agent uuid) OWNER TO owner;

--
-- Name: may_manage_holder(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may_manage_holder(agent uuid) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select case
        when agent is null then identity.may('roles.manage')
        else identity.may_manage(agent)
    end
$$;


ALTER FUNCTION identity.may_manage_holder(agent uuid) OWNER TO owner;

--
-- Name: may_stop(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may_stop(agent uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select exists (
        select from auth.agent_places
        where org_id = caller.org_id and agent_id = agent
    ) and (
        identity.may_manage(agent) or identity.may('orgs.stop')
        or (caller.caller_id <> agent and caller.caller_id = any(identity.line_of(agent)))
    )
    from identity.caller() as caller
$$;


ALTER FUNCTION identity.may_stop(agent uuid) OWNER TO owner;

--
-- Name: may_use_tool(text, text, boolean); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.may_use_tool(tool text, privilege text, needs_grant boolean) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select coalesce(
        (privilege is null or identity.may(privilege))
        and case caller.principal
            when 'person' then true
            when 'agent' then not needs_grant
                or identity.has_tool(caller.org_id, caller.caller_id, tool)
        end,
        false
    )
    from identity.caller() as caller
$$;


ALTER FUNCTION identity.may_use_tool(tool text, privilege text, needs_grant boolean) OWNER TO owner;

--
-- Name: operator_lift(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.operator_lift(org uuid) RETURNS uuid
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$ select auth.lift_stop(org, null) $$;


ALTER FUNCTION identity.operator_lift(org uuid) OWNER TO owner;

--
-- Name: operator_resume(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.operator_resume(org uuid) RETURNS SETOF uuid
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$ select auth.resume_agents(org, null) $$;


ALTER FUNCTION identity.operator_resume(org uuid) OWNER TO owner;

--
-- Name: operator_stop(uuid, text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.operator_stop(org uuid, reason text) RETURNS uuid
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$ select auth.stop_org(org, reason, null) $$;


ALTER FUNCTION identity.operator_stop(org uuid, reason text) OWNER TO owner;

--
-- Name: place_agent(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.place_agent(agent uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
begin
    if caller.org_id is null or not identity.may('agents.add') then
        perform identity.refuse('not_allowed');
    end if;
    perform identity.lock_org();
    if exists (
        select from auth.org_stops as stop
        where stop.org_id = caller.org_id and stop.lifted_at is null
    ) then
        perform identity.refuse('org_stopped');
    end if;
    if not exists (
        select from identity.all_members as member
        where member.org_id = caller.org_id and member.user_id = agent and member.kind = 'agent'
    ) then
        perform identity.refuse('not_a_member');
    end if;

    if not exists (select from auth.agents as known where known.id = agent) then
        insert into auth.agents (id, parent_id)
        values (agent, case when caller.principal = 'agent' then caller.caller_id end);
    elsif not exists (
        select from auth.agent_sponsors as sponsor
        where sponsor.agent_id = place_agent.agent and sponsor.person_id = caller.caller_id
            and sponsor.accepted_at is not null
    ) then
        perform identity.refuse('not_sponsor');
    end if;
    if (
        select cardinality(identity.line_of(agent)) <= least(value, (
            select min(place.depth_limit)
            from auth.agent_places as place
            where place.org_id = caller.org_id
                and place.agent_id = any(caller.parent_agents || caller.caller_id)
        ))
        from auth.app_limits where name = 'agent_levels'
    ) is not true then
        perform identity.refuse('too_many_levels');
    end if;

    insert into auth.agent_places as place (org_id, agent_id, person_id)
    values (
        caller.org_id, agent, case when caller.principal = 'agent' then caller.person_behind end
    )
    on conflict (org_id, agent_id) do update set removed_as = null
    where case place.removed_as
        when 'manager' then identity.may('agents.manage')
        when 'sponsor' then identity.may_manage(place.agent_id) or not exists (
            select from auth.agent_sponsors as sponsor
            where sponsor.org_id = place.org_id
                and sponsor.agent_id = any(identity.line_of(place.agent_id))
                and sponsor.accepted_at is not null
        )
        else identity.may_manage(place.agent_id)
    end;
    if not found then
        perform identity.refuse('not_manager');
    end if;
    if caller.principal = 'person' then
        insert into auth.agent_sponsors (org_id, agent_id, person_id, accepted_at)
        values (caller.org_id, agent, caller.caller_id, now())
        on conflict (org_id, agent_id, person_id) do update
        set accepted_at = coalesce(agent_sponsors.accepted_at, now());
        -- An agent that was here before still has the extra privileges it was given then.
        perform identity.check_giving('stand_for', agent);
    end if;
end
$$;


ALTER FUNCTION identity.place_agent(agent uuid) OWNER TO owner;

--
-- Name: plan_of(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.plan_of(org uuid) RETURNS TABLE(plan text, status text)
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select subscription.plan, subscription.status
    from identity.all_subscriptions as subscription
    where subscription.org = plan_of.org::text
$$;


ALTER FUNCTION identity.plan_of(org uuid) OWNER TO owner;

--
-- Name: privileges_of(text[], uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.privileges_of(roles text[], org uuid) RETURNS text[]
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select array(
        select distinct unnest(role.privileges)
        from identity.all_roles as role
        where role.name = any(privileges_of.roles)
            and (role.org_id is null or role.org_id = privileges_of.org)
    )
$$;


ALTER FUNCTION identity.privileges_of(roles text[], org uuid) OWNER TO owner;

--
-- Name: refuse(text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.refuse(reason text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
begin
    if reason is not null then
        raise insufficient_privilege using constraint = reason, message = 'Refused: ' || reason;
    end if;
end
$$;


ALTER FUNCTION identity.refuse(reason text) OWNER TO owner;

--
-- Name: resume_agents(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.resume_agents(agent uuid DEFAULT NULL::uuid) RETURNS SETOF uuid
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select identity.check_resuming();
    select auth.resume_agents(org_id, agent) from identity.caller();
$$;


ALTER FUNCTION identity.resume_agents(agent uuid) OWNER TO owner;

--
-- Name: rights_of(uuid, uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.rights_of(org uuid, account uuid) RETURNS TABLE(kind text, refused_because text, allowed_privileges text[], privileges text[])
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select
        member.kind, coalesce(agent.refused_because, member.refused_because),
        coalesce(agent.allowed_privileges, '{}'),
        case member.kind when 'agent' then coalesce(agent.privileges, '{}')
            else member.privileges end
    from identity.all_members as member
    left join identity.agent_rights(org, identity.line_of(account)) as agent
        on agent.agent_id = member.user_id
    where member.org_id = org and member.user_id = account
$$;


ALTER FUNCTION identity.rights_of(org uuid, account uuid) OWNER TO owner;

--
-- Name: set_child_rules(uuid, boolean, jsonb, bigint); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.set_child_rules(agent uuid, may_create_children boolean, children_ceiling jsonb, depth_limit bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
    old auth.agent_places;
    ceiling jsonb := children_ceiling;
    given text[] := '{}';
    line constant uuid[] := identity.line_of(agent);
begin
    perform identity.lock_org();
    if not identity.may_manage(agent) then
        perform identity.refuse('not_manager');
    end if;
    select place.* into old
    from auth.agent_places as place
    where place.org_id = caller.org_id and place.agent_id = set_child_rules.agent;

    if may_create_children and not old.may_create_children then
        given := '{agents.add}';
    end if;
    if old.children_ceiling is not null then
        if ceiling is null then
            select jsonb_build_object(
                'privileges', held.allowed_privileges || '{agents.add}' || array(
                    select taken.privilege from auth.agent_restrictions as taken
                    where taken.org_id = caller.org_id and taken.agent_id = any(line)
                        and taken.privilege is not null
                ),
                'tools', array(
                    select tool_grant.tool from auth.tool_grants as tool_grant
                    where tool_grant.org_id = caller.org_id
                        and identity.has_tool(caller.org_id, agent, tool_grant.tool)
                    union
                    select taken.tool from auth.agent_restrictions as taken
                    where taken.org_id = caller.org_id and taken.agent_id = any(line)
                        and taken.tool is not null
                )
            ) into ceiling
            from identity.rights_of(caller.org_id, agent) as held;
            -- What the role allows that it, or one above it, comes back with is not known yet.
            if not found or exists (
                select unnest(line)
                except select user_id from identity.all_members where org_id = caller.org_id
            ) then
                perform identity.refuse('not_a_member');
            end if;
        end if;
        given := given || array(
            select jsonb_array_elements_text(ceiling -> 'privileges')
            except select jsonb_array_elements_text(old.children_ceiling -> 'privileges')
        );
        if exists (
            select from jsonb_array_elements_text(ceiling -> 'tools') as freed (tool)
            where not coalesce(old.children_ceiling -> 'tools' ? freed.tool, false)
                and not identity.may_give_tool(freed.tool)
        ) then
            perform identity.refuse('gives_more');
        end if;
    end if;
    perform identity.refuse(identity.giving_refused_because(given));

    update auth.agent_places as place
    set may_create_children = set_child_rules.may_create_children,
        children_ceiling = set_child_rules.children_ceiling,
        depth_limit = set_child_rules.depth_limit
    where place.org_id = caller.org_id and place.agent_id = set_child_rules.agent;
end
$$;


ALTER FUNCTION identity.set_child_rules(agent uuid, may_create_children boolean, children_ceiling jsonb, depth_limit bigint) OWNER TO owner;

--
-- Name: signed_in_recently(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.signed_in_recently() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select coalesce(
        credential in ('own_key', 'oauth_connection')
        or signed_in_at > now() - (
            select make_interval(hours => value::int)
            from auth.app_limits where name = 'recent_sign_in_hours'
        ),
        false
    )
    from identity.caller()
$$;


ALTER FUNCTION identity.signed_in_recently() OWNER TO owner;

--
-- Name: stands(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.stands(credential_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select exists (
        select from identity.all_credentials as known
        cross join lateral identity.look_at_credential(known.id, known.org_id) as caller
        where known.id = stands.credential_id and caller.refused_because is null
    )
$$;


ALTER FUNCTION identity.stands(credential_id uuid) OWNER TO owner;

--
-- Name: stop_agents(text); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.stop_agents(reason text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
begin
    if caller.org_id is null or not identity.may('orgs.stop') then
        perform identity.refuse('not_allowed');
    end if;
    return auth.stop_org(caller.org_id, reason, caller.caller_id);
end
$$;


ALTER FUNCTION identity.stop_agents(reason text) OWNER TO owner;

--
-- Name: take_over(uuid); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.take_over(agent uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
begin
    perform identity.lock_org();
    perform identity.check_giving('stand_for', agent);
    if not identity.may_manage(agent) then
        perform identity.refuse('not_manager');
    end if;
    if not exists (
        select from auth.agents as child where child.id = agent and child.parent_id is not null
    ) then
        perform identity.refuse('not_a_child');
    end if;
    update auth.agent_places as place set person_id = caller.caller_id
    where place.org_id = caller.org_id and place.agent_id = take_over.agent
        and not exists (
            select from identity.all_members as member
            where member.org_id = place.org_id and member.user_id = place.person_id
        );
    if not found then
        perform identity.refuse('has_person_behind');
    end if;
end
$$;


ALTER FUNCTION identity.take_over(agent uuid) OWNER TO owner;

--
-- Name: version(); Type: FUNCTION; Schema: identity; Owner: owner
--

CREATE FUNCTION identity.version() RETURNS bigint
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$ select 1 $$;


ALTER FUNCTION identity.version() OWNER TO owner;

--
-- Name: signal(uuid, text); Type: FUNCTION; Schema: realtime; Owner: owner
--

CREATE FUNCTION realtime.signal(org uuid, topic text) RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select pg_notify('realtime', jsonb_build_object('org_id', org, 'topic', topic)::text)
$$;


ALTER FUNCTION realtime.signal(org uuid, topic text) OWNER TO owner;

--
-- Name: guard_session_update(); Type: FUNCTION; Schema: work; Owner: owner
--

CREATE FUNCTION work.guard_session_update() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
declare
    caller constant identity.caller := identity.caller();
    states constant text[] := array['dispatched', 'launching', 'running', 'ended'];
begin
    if caller.principal = 'connection' and caller.caller_id = old.connection_id then
        if new.stop_requested_at is distinct from old.stop_requested_at
            -- Nor a state that has no place in the order.
            or (
                array_position(states, new.status) >= array_position(states, old.status)
            ) is not true
        then
            raise insufficient_privilege
            using constraint = 'session_report_not_allowed',
                message = 'A controller reports forwards and stops nothing.';
        end if;
    elsif new.stop_requested_at is null or new.stop_requested_at <> old.stop_requested_at
        or (new.session_ref, new.started_at) is distinct from (old.session_ref, old.started_at)
        or (
            (new.status, new.exit_reason, new.ended_at)
            is distinct from (old.status, old.exit_reason, old.ended_at)
            and (old.status, new.status, new.exit_reason)
            is distinct from ('dispatched', 'ended', 'stopped_by_person')
        )
    then
        raise insufficient_privilege
        using constraint = 'session_stop_not_allowed',
            message = 'Whoever stops a session reports nothing about it.';
    end if;
    return new;
end
$$;


ALTER FUNCTION work.guard_session_update() OWNER TO owner;

--
-- Name: may_stop(uuid, uuid); Type: FUNCTION; Schema: work; Owner: owner
--

CREATE FUNCTION work.may_stop(session uuid, agent uuid) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    select caller.principal in ('person', 'agent') and case
        when caller.session_id is not null then caller.session_id = session
        else identity.may('content.write') or identity.may_stop(agent)
    end
    from identity.caller() as caller
$$;


ALTER FUNCTION work.may_stop(session uuid, agent uuid) OWNER TO owner;

--
-- Name: subjects; Type: TABLE; Schema: analytics; Owner: owner
--

CREATE TABLE analytics.subjects (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    person_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY analytics.subjects FORCE ROW LEVEL SECURITY;


ALTER TABLE analytics.subjects OWNER TO owner;

--
-- Name: entries; Type: TABLE; Schema: audit; Owner: owner
--

CREATE TABLE audit.entries (
    id uuid DEFAULT uuidv7() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    org_id uuid,
    person_id uuid,
    operation text NOT NULL,
    status bigint,
    follows uuid,
    caller uuid,
    principal text NOT NULL,
    on_behalf_of uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    parent_agents uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    credential text,
    client text,
    session_id uuid,
    objects jsonb NOT NULL,
    search tsvector GENERATED ALWAYS AS ((to_tsvector('simple'::regconfig, replace(operation, '.'::text, ' '::text)) || jsonb_to_tsvector('simple'::regconfig, objects, '["string"]'::jsonb))) STORED NOT NULL,
    CONSTRAINT entries_credential CHECK ((credential = ANY (ARRAY['own_key'::text, 'session_key'::text, 'oauth_connection'::text]))),
    CONSTRAINT entries_objects CHECK ((objects = jsonb_path_query_array(objects, 'strict $[*]?((@."type" like_regex "^[a-z_]+$" && (@."id" like_regex "^[0-9a-f-]{36}$" || @."type" == "product" && @."id" like_regex "^https://[^[:space:]]+$")) && !(exists (@.keyvalue()?(@."key" != "type" && @."key" != "id"))))'::jsonpath))),
    CONSTRAINT entries_one_owner CHECK (((org_id IS NULL) OR (person_id IS NULL))),
    CONSTRAINT entries_principal CHECK ((principal = ANY (ARRAY['person'::text, 'agent'::text, 'connection'::text, 'operator'::text, 'system'::text]))),
    CONSTRAINT entries_system CHECK (((principal <> 'system'::text) OR (COALESCE(client, ''::text) ~ '^(stripe|[a-z_]+[.][a-z0-9_-]+)$'::text)))
);

ALTER TABLE ONLY audit.entries FORCE ROW LEVEL SECURITY;


ALTER TABLE audit.entries OWNER TO owner;

--
-- Name: account_closings; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.account_closings (
    person_id uuid NOT NULL,
    closed_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY auth.account_closings FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.account_closings OWNER TO owner;

--
-- Name: agent_connections; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agent_connections (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    agent_id uuid NOT NULL,
    person_id uuid NOT NULL,
    client text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    withdrawn_at timestamp with time zone
);

ALTER TABLE ONLY auth.agent_connections FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agent_connections OWNER TO owner;

--
-- Name: agent_places; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agent_places (
    org_id uuid NOT NULL,
    agent_id uuid NOT NULL,
    person_id uuid,
    may_create_children boolean DEFAULT true NOT NULL,
    children_ceiling jsonb,
    depth_limit bigint,
    removed_as text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT agent_places_children_ceiling CHECK (((jsonb_typeof((children_ceiling -> 'privileges'::text)) = 'array'::text) AND (jsonb_typeof((children_ceiling -> 'tools'::text)) = 'array'::text))),
    CONSTRAINT agent_places_depth_limit CHECK ((depth_limit > 0)),
    CONSTRAINT agent_places_removed_as CHECK ((removed_as = ANY (ARRAY['sponsor'::text, 'manager'::text])))
);

ALTER TABLE ONLY auth.agent_places FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agent_places OWNER TO owner;

--
-- Name: agent_privileges; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agent_privileges (
    org_id uuid NOT NULL,
    agent_id uuid NOT NULL,
    privilege text NOT NULL,
    given_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY auth.agent_privileges FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agent_privileges OWNER TO owner;

--
-- Name: agent_restrictions; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agent_restrictions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    agent_id uuid NOT NULL,
    privilege text,
    tool text,
    set_as text NOT NULL,
    set_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT agent_restrictions_one_thing CHECK ((num_nonnulls(privilege, tool) = 1)),
    CONSTRAINT agent_restrictions_set_as CHECK ((set_as = ANY (ARRAY['sponsor'::text, 'manager'::text])))
);

ALTER TABLE ONLY auth.agent_restrictions FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agent_restrictions OWNER TO owner;

--
-- Name: agent_sponsors; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agent_sponsors (
    org_id uuid NOT NULL,
    agent_id uuid NOT NULL,
    person_id uuid NOT NULL,
    accepted_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY auth.agent_sponsors FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agent_sponsors OWNER TO owner;

--
-- Name: agent_suspensions; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agent_suspensions (
    org_id uuid NOT NULL,
    agent_id uuid NOT NULL,
    set_as text NOT NULL,
    set_by uuid,
    set_at timestamp with time zone DEFAULT now() NOT NULL,
    reason text NOT NULL,
    CONSTRAINT agent_suspensions_set_as CHECK ((set_as = ANY (ARRAY['sponsor'::text, 'manager'::text, 'stop'::text]))),
    CONSTRAINT agent_suspensions_set_by CHECK (((set_by IS NOT NULL) OR (set_as = 'stop'::text)))
);

ALTER TABLE ONLY auth.agent_suspensions FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agent_suspensions OWNER TO owner;

--
-- Name: agents; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.agents (
    id uuid NOT NULL,
    parent_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY auth.agents FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.agents OWNER TO owner;

--
-- Name: app_limits; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.app_limits (
    name text NOT NULL,
    value bigint NOT NULL
);

ALTER TABLE ONLY auth.app_limits FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.app_limits OWNER TO owner;

--
-- Name: app_roles; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.app_roles (
    name text NOT NULL,
    privileges text[] NOT NULL,
    is_for_people_only boolean NOT NULL
);

ALTER TABLE ONLY auth.app_roles FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.app_roles OWNER TO owner;

--
-- Name: exports; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.exports (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid,
    person_id uuid,
    requested_by uuid NOT NULL,
    status text DEFAULT 'building'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone,
    main_key_id text,
    key_wrapped bytea,
    CONSTRAINT exports_key CHECK ((length(key_wrapped) = 40)),
    CONSTRAINT exports_one_owner CHECK ((num_nonnulls(org_id, person_id) = 1)),
    CONSTRAINT exports_ready CHECK (((status <> 'ready'::text) OR (num_nulls(expires_at, main_key_id, key_wrapped) = 0))),
    CONSTRAINT exports_status CHECK ((status = ANY (ARRAY['building'::text, 'ready'::text, 'failed'::text])))
);

ALTER TABLE ONLY auth.exports FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.exports OWNER TO owner;

--
-- Name: keys; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.keys (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    kind text NOT NULL,
    library_key_id uuid,
    agent_id uuid,
    person_id uuid,
    signed_in_at timestamp with time zone,
    session_id uuid,
    ordered_with uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone,
    last_used_at timestamp with time zone,
    withdrawn_at timestamp with time zone,
    CONSTRAINT keys_kind CHECK (
CASE kind
    WHEN 'agent'::text THEN ((num_nulls(agent_id, person_id) = 0) AND (session_id IS NULL))
    WHEN 'session'::text THEN (num_nulls(agent_id, person_id, session_id, expires_at) = 0)
    WHEN 'controller'::text THEN (num_nonnulls(agent_id, person_id, session_id) = 0)
    ELSE false
END)
);

ALTER TABLE ONLY auth.keys FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.keys OWNER TO owner;

--
-- Name: org_closings; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.org_closings (
    org_id uuid NOT NULL,
    closed_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY auth.org_closings FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.org_closings OWNER TO owner;

--
-- Name: org_stops; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.org_stops (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    reason text NOT NULL,
    stopped_by uuid,
    stopped_at timestamp with time zone DEFAULT now() NOT NULL,
    lifted_by uuid,
    lifted_at timestamp with time zone
);

ALTER TABLE ONLY auth.org_stops FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.org_stops OWNER TO owner;

--
-- Name: products; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.products (
    client text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY auth.products FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.products OWNER TO owner;

--
-- Name: sensitive_privileges; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.sensitive_privileges (
    name text NOT NULL
);

ALTER TABLE ONLY auth.sensitive_privileges FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.sensitive_privileges OWNER TO owner;

--
-- Name: tool_grants; Type: TABLE; Schema: auth; Owner: owner
--

CREATE TABLE auth.tool_grants (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    agent_id uuid,
    role text,
    tool text NOT NULL,
    granted_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tool_grants_one_holder CHECK ((num_nonnulls(agent_id, role) = 1))
);

ALTER TABLE ONLY auth.tool_grants FORCE ROW LEVEL SECURITY;


ALTER TABLE auth.tool_grants OWNER TO owner;

--
-- Name: account; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.account (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "accountId" text NOT NULL,
    "providerId" text NOT NULL,
    "userId" uuid NOT NULL,
    "accessToken" text,
    "refreshToken" text,
    "idToken" text,
    "accessTokenExpiresAt" timestamp with time zone,
    "refreshTokenExpiresAt" timestamp with time zone,
    scope text,
    password text,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL,
    "companyAccountHash" text
);


ALTER TABLE better_auth.account OWNER TO owner;

--
-- Name: apikey; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.apikey (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "configId" text NOT NULL,
    name text,
    start text,
    "referenceId" text NOT NULL,
    prefix text,
    key text NOT NULL,
    "refillInterval" integer,
    "refillAmount" integer,
    "lastRefillAt" timestamp with time zone,
    enabled boolean,
    "rateLimitEnabled" boolean,
    "rateLimitTimeWindow" integer,
    "rateLimitMax" integer,
    "requestCount" integer,
    remaining integer,
    "lastRequest" timestamp with time zone,
    "expiresAt" timestamp with time zone,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL,
    permissions text,
    metadata text
);


ALTER TABLE better_auth.apikey OWNER TO owner;

--
-- Name: deviceCode; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."deviceCode" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "deviceCode" text NOT NULL,
    "userCode" text NOT NULL,
    "userId" text,
    "expiresAt" timestamp with time zone NOT NULL,
    status text NOT NULL,
    "lastPolledAt" timestamp with time zone,
    "pollingInterval" integer,
    "clientId" text,
    scope text,
    resources jsonb,
    "oauthClientId" text,
    "referenceId" text,
    "authTime" timestamp with time zone,
    acr text,
    amr jsonb
);


ALTER TABLE better_auth."deviceCode" OWNER TO owner;

--
-- Name: invitation; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.invitation (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "organizationId" uuid NOT NULL,
    email text NOT NULL,
    role text,
    "teamId" text,
    status text NOT NULL,
    "expiresAt" timestamp with time zone NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "inviterId" uuid NOT NULL,
    "sentAt" timestamp with time zone
);


ALTER TABLE better_auth.invitation OWNER TO owner;

--
-- Name: jwks; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.jwks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "publicKey" text NOT NULL,
    "privateKey" text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "expiresAt" timestamp with time zone,
    alg text,
    crv text
);


ALTER TABLE better_auth.jwks OWNER TO owner;

--
-- Name: member; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.member (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "organizationId" uuid NOT NULL,
    "userId" uuid NOT NULL,
    role text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "deletedInDirectory" text
);


ALTER TABLE better_auth.member OWNER TO owner;

--
-- Name: oauthAccessToken; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthAccessToken" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    token text NOT NULL,
    "clientId" text NOT NULL,
    "sessionId" uuid,
    "userId" uuid,
    "referenceId" text,
    "authorizationCodeId" text,
    resources jsonb,
    "requestedUserInfoClaims" jsonb,
    "refreshId" uuid,
    "grantId" text,
    "expiresAt" timestamp with time zone NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    revoked timestamp with time zone,
    confirmation jsonb,
    act jsonb,
    "accessTokenClaims" jsonb,
    scopes jsonb NOT NULL
);


ALTER TABLE better_auth."oauthAccessToken" OWNER TO owner;

--
-- Name: oauthClient; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthClient" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "clientId" text NOT NULL,
    "clientSecret" text,
    "clientDiscoveryId" text,
    disabled boolean,
    "skipConsent" boolean,
    "enableEndSession" boolean,
    "subjectType" text,
    "idTokenSignedResponseAlg" text,
    "sectorIdentifier" text,
    scopes jsonb,
    "clientCredentialsScopes" jsonb,
    "userId" uuid,
    "createdAt" timestamp with time zone,
    "updatedAt" timestamp with time zone,
    "expiresAt" timestamp with time zone,
    name text,
    uri text,
    icon text,
    contacts jsonb,
    tos text,
    policy text,
    "softwareId" text,
    "softwareVersion" text,
    "softwareStatement" text,
    "redirectUris" jsonb NOT NULL,
    "postLogoutRedirectUris" jsonb,
    "backchannelLogoutUri" text,
    "backchannelLogoutSessionRequired" boolean,
    "frontchannelLogoutUri" text,
    "frontchannelLogoutSessionRequired" boolean,
    "tokenEndpointAuthMethod" text,
    "applicationType" text,
    jwks text,
    "jwksUri" text,
    "grantTypes" jsonb,
    "responseTypes" jsonb,
    "requirePKCE" boolean,
    "dpopBoundAccessTokens" boolean,
    "requirePushedAuthorizationRequests" boolean,
    "referenceId" text,
    metadata jsonb
);


ALTER TABLE better_auth."oauthClient" OWNER TO owner;

--
-- Name: oauthClientAssertion; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthClientAssertion" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "expiresAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."oauthClientAssertion" OWNER TO owner;

--
-- Name: oauthClientResource; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthClientResource" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "clientId" text NOT NULL,
    "resourceId" text NOT NULL,
    metadata jsonb,
    "createdAt" timestamp with time zone
);


ALTER TABLE better_auth."oauthClientResource" OWNER TO owner;

--
-- Name: oauthConsent; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthConsent" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "clientId" text NOT NULL,
    "userId" uuid,
    "referenceId" text,
    resources jsonb,
    "requestedUserInfoClaims" jsonb,
    scopes jsonb NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."oauthConsent" OWNER TO owner;

--
-- Name: oauthRefreshToken; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthRefreshToken" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    token text NOT NULL,
    "clientId" text NOT NULL,
    "sessionId" uuid,
    "userId" uuid NOT NULL,
    "referenceId" text,
    "authorizationCodeId" text,
    "grantId" text,
    resources jsonb,
    "requestedUserInfoClaims" jsonb,
    "expiresAt" timestamp with time zone NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    revoked timestamp with time zone,
    "rotatedAt" timestamp with time zone,
    "rotationReplayResponse" text,
    "rotationReplayExpiresAt" timestamp with time zone,
    "authTime" timestamp with time zone,
    acr text,
    amr jsonb,
    confirmation jsonb,
    scopes jsonb NOT NULL
);


ALTER TABLE better_auth."oauthRefreshToken" OWNER TO owner;

--
-- Name: oauthResource; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."oauthResource" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    identifier text NOT NULL,
    name text NOT NULL,
    "accessTokenTtl" integer,
    "refreshTokenTtl" integer,
    "accessTokenFormat" text,
    "signingAlgorithm" text,
    "signingKeyId" text,
    "allowedScopes" jsonb,
    "customClaims" jsonb,
    "dpopBoundAccessTokensRequired" boolean,
    disabled boolean,
    "createdAt" timestamp with time zone,
    "updatedAt" timestamp with time zone,
    "policyVersion" integer,
    metadata jsonb
);


ALTER TABLE better_auth."oauthResource" OWNER TO owner;

--
-- Name: organization; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.organization (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    slug text NOT NULL,
    logo text,
    "createdAt" timestamp with time zone NOT NULL,
    metadata text,
    "requireSecondFactor" boolean NOT NULL,
    "stripeCustomerId" text
);


ALTER TABLE better_auth.organization OWNER TO owner;

--
-- Name: organizationRole; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."organizationRole" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "organizationId" uuid NOT NULL,
    role text NOT NULL,
    permission text NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "updatedAt" timestamp with time zone
);


ALTER TABLE better_auth."organizationRole" OWNER TO owner;

--
-- Name: passkey; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.passkey (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text,
    "publicKey" text NOT NULL,
    "userId" uuid NOT NULL,
    "credentialID" text NOT NULL,
    counter integer NOT NULL,
    "deviceType" text NOT NULL,
    "backedUp" boolean NOT NULL,
    transports text,
    "createdAt" timestamp with time zone,
    aaguid text
);


ALTER TABLE better_auth.passkey OWNER TO owner;

--
-- Name: rateLimit; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."rateLimit" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    key text NOT NULL,
    count integer NOT NULL,
    "lastRequest" bigint NOT NULL
);


ALTER TABLE better_auth."rateLimit" OWNER TO owner;

--
-- Name: scimConnectionBinding; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimConnectionBinding" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionId" text NOT NULL,
    "connectionKey" text NOT NULL,
    "provisioningDomainId" text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "decommissionedAt" timestamp with time zone,
    "decommissionStatus" text NOT NULL,
    "decommissionCursorUserId" text,
    "decommissionReconciledUserCount" integer NOT NULL,
    "decommissionBatchCount" integer NOT NULL,
    "decommissionRevision" integer NOT NULL,
    "decommissionCompletedAt" timestamp with time zone,
    "decommissionLeaseId" text,
    "decommissionLeaseExpiresAt" timestamp with time zone
);


ALTER TABLE better_auth."scimConnectionBinding" OWNER TO owner;

--
-- Name: scimGroup; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimGroup" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionId" text NOT NULL,
    "provisioningDomainId" text NOT NULL,
    revision integer NOT NULL,
    "displayName" text NOT NULL,
    "displayNameKey" text NOT NULL,
    "externalId" text,
    "externalIdKey" text,
    "orderKey" text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimGroup" OWNER TO owner;

--
-- Name: scimGroupMember; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimGroupMember" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionId" text NOT NULL,
    "groupId" uuid NOT NULL,
    "scimUserId" uuid NOT NULL,
    "membershipKey" text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimGroupMember" OWNER TO owner;

--
-- Name: scimIdentityTombstone; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimIdentityTombstone" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionId" text NOT NULL,
    "provisioningDomainId" text NOT NULL,
    "externalId" text NOT NULL,
    "externalIdKey" text NOT NULL,
    "userId" uuid NOT NULL,
    profile text NOT NULL,
    "deletedAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimIdentityTombstone" OWNER TO owner;

--
-- Name: scimManagedConnection; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimManagedConnection" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "creationRequestId" text NOT NULL,
    "connectionId" text NOT NULL,
    "provisioningDomainId" text NOT NULL,
    status text NOT NULL,
    revision integer NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "createdBy" text NOT NULL,
    "decommissionStartedAt" timestamp with time zone,
    "decommissionStartedBy" text,
    "decommissionedAt" timestamp with time zone,
    "decommissionedBy" text
);


ALTER TABLE better_auth."scimManagedConnection" OWNER TO owner;

--
-- Name: scimManagedConnectionEvent; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimManagedConnectionEvent" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionRecordId" uuid NOT NULL,
    "eventKey" text NOT NULL,
    sequence integer NOT NULL,
    type text NOT NULL,
    "actorId" text NOT NULL,
    "credentialId" text,
    "createdAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimManagedConnectionEvent" OWNER TO owner;

--
-- Name: scimManagedCredential; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimManagedCredential" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionRecordId" uuid NOT NULL,
    "credentialId" text NOT NULL,
    "tokenDigest" text NOT NULL,
    "hashVersion" text NOT NULL,
    "activeSlotKey" text NOT NULL,
    status text NOT NULL,
    "serializedScopes" text NOT NULL,
    "expiresAt" timestamp with time zone NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "createdBy" text NOT NULL,
    "lastUsedAt" timestamp with time zone,
    "revokedAt" timestamp with time zone,
    "revokedBy" text,
    "decommissionedAt" timestamp with time zone
);


ALTER TABLE better_auth."scimManagedCredential" OWNER TO owner;

--
-- Name: scimProjectionGrant; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimProjectionGrant" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionId" text NOT NULL,
    "provisioningDomainId" text NOT NULL,
    "scimUserId" uuid NOT NULL,
    "userId" uuid NOT NULL,
    "sourceKind" text NOT NULL,
    "sourceId" text NOT NULL,
    "sourceValue" text,
    role text NOT NULL,
    "grantKey" text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimProjectionGrant" OWNER TO owner;

--
-- Name: scimSubject; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimSubject" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "userId" uuid NOT NULL,
    "profileSourceId" text,
    revision integer NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimSubject" OWNER TO owner;

--
-- Name: scimUser; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."scimUser" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "connectionId" text NOT NULL,
    "provisioningDomainId" text NOT NULL,
    "userId" uuid NOT NULL,
    "connectionUserKey" text NOT NULL,
    "userName" text NOT NULL,
    "userNameKey" text NOT NULL,
    "primaryEmail" text NOT NULL,
    "workEmailValueIndex" text NOT NULL,
    "emailValueIndex" text NOT NULL,
    "displayName" text NOT NULL,
    "formattedName" text NOT NULL,
    "givenName" text,
    "familyName" text,
    "serializedEmails" text NOT NULL,
    "serializedAttributes" text,
    "externalId" text,
    "externalIdKey" text,
    active boolean NOT NULL,
    "orderKey" text NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL
);


ALTER TABLE better_auth."scimUser" OWNER TO owner;

--
-- Name: session; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.session (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "expiresAt" timestamp with time zone NOT NULL,
    token text NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "updatedAt" timestamp with time zone NOT NULL,
    "ipAddress" text,
    "userAgent" text,
    "userId" uuid NOT NULL,
    "impersonatedBy" text,
    "activeOrganizationId" text,
    "activeTeamId" text,
    "secondFactorAt" timestamp with time zone,
    "secondFactorFailures" integer
);


ALTER TABLE better_auth.session OWNER TO owner;

--
-- Name: ssoProvider; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."ssoProvider" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    issuer text NOT NULL,
    "oidcConfig" text,
    "samlConfig" text,
    "userId" uuid NOT NULL,
    "providerId" text NOT NULL,
    "organizationId" text,
    domain text NOT NULL,
    "domainVerified" boolean
);


ALTER TABLE better_auth."ssoProvider" OWNER TO owner;

--
-- Name: subscription; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.subscription (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    plan text NOT NULL,
    "referenceId" text NOT NULL,
    "stripeCustomerId" text,
    "stripeSubscriptionId" text,
    status text NOT NULL,
    "periodStart" timestamp with time zone,
    "periodEnd" timestamp with time zone,
    "trialStart" timestamp with time zone,
    "trialEnd" timestamp with time zone,
    "cancelAtPeriodEnd" boolean,
    "cancelAt" timestamp with time zone,
    "canceledAt" timestamp with time zone,
    "endedAt" timestamp with time zone,
    seats integer,
    "billingInterval" text,
    "stripeScheduleId" text
);


ALTER TABLE better_auth.subscription OWNER TO owner;

--
-- Name: team; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.team (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    "memberCount" integer NOT NULL,
    "organizationId" uuid NOT NULL,
    "createdAt" timestamp with time zone NOT NULL,
    "updatedAt" timestamp with time zone
);


ALTER TABLE better_auth.team OWNER TO owner;

--
-- Name: teamMember; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."teamMember" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    "teamId" uuid NOT NULL,
    "userId" uuid NOT NULL,
    "membershipKey" text,
    "createdAt" timestamp with time zone
);


ALTER TABLE better_auth."teamMember" OWNER TO owner;

--
-- Name: twoFactor; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."twoFactor" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    secret text NOT NULL,
    "backupCodes" text NOT NULL,
    "userId" uuid NOT NULL,
    verified boolean,
    "failedVerificationCount" integer,
    "lockedUntil" timestamp with time zone
);


ALTER TABLE better_auth."twoFactor" OWNER TO owner;

--
-- Name: user; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth."user" (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    email text NOT NULL,
    "emailVerified" boolean NOT NULL,
    image text,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "updatedAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    username text,
    "displayUsername" text,
    "twoFactorEnabled" boolean,
    role text,
    banned boolean,
    "banReason" text,
    "banExpires" timestamp with time zone,
    "stripeCustomerId" text,
    kind text NOT NULL,
    "addressHash" text
);


ALTER TABLE better_auth."user" OWNER TO owner;

--
-- Name: verification; Type: TABLE; Schema: better_auth; Owner: owner
--

CREATE TABLE better_auth.verification (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    identifier text NOT NULL,
    value text NOT NULL,
    "expiresAt" timestamp with time zone NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "updatedAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE better_auth.verification OWNER TO owner;

--
-- Name: plan_limits; Type: TABLE; Schema: billing; Owner: owner
--

CREATE TABLE billing.plan_limits (
    plan text NOT NULL,
    people bigint NOT NULL
);

ALTER TABLE ONLY billing.plan_limits FORCE ROW LEVEL SECURITY;


ALTER TABLE billing.plan_limits OWNER TO owner;

--
-- Name: announcements; Type: TABLE; Schema: core; Owner: owner
--

CREATE TABLE core.announcements (
    only_row boolean DEFAULT true NOT NULL,
    title text NOT NULL,
    body text NOT NULL,
    link text,
    announced_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT announcements_link CHECK ((link ~ '^https?://'::text)),
    CONSTRAINT announcements_one_row CHECK (only_row)
);

ALTER TABLE ONLY core.announcements FORCE ROW LEVEL SECURITY;


ALTER TABLE core.announcements OWNER TO owner;

--
-- Name: app_settings; Type: TABLE; Schema: core; Owner: owner
--

CREATE TABLE core.app_settings (
    only_row boolean DEFAULT true NOT NULL,
    sign_up text DEFAULT 'invitation'::text NOT NULL,
    org_creation text DEFAULT 'everybody'::text NOT NULL,
    billing_on boolean DEFAULT false NOT NULL,
    CONSTRAINT app_settings_one_row CHECK (only_row),
    CONSTRAINT app_settings_org_creation CHECK ((org_creation = ANY (ARRAY['everybody'::text, 'operator'::text]))),
    CONSTRAINT app_settings_sign_up CHECK ((sign_up = ANY (ARRAY['open'::text, 'invitation'::text])))
);

ALTER TABLE ONLY core.app_settings FORCE ROW LEVEL SECURITY;


ALTER TABLE core.app_settings OWNER TO owner;

--
-- Name: call_counts; Type: TABLE; Schema: core; Owner: owner
--

CREATE UNLOGGED TABLE core.call_counts (
    key text NOT NULL,
    minute timestamp with time zone NOT NULL,
    calls bigint NOT NULL
)
WITH (fillfactor='70');

ALTER TABLE ONLY core.call_counts FORCE ROW LEVEL SECURITY;


ALTER TABLE core.call_counts OWNER TO owner;

--
-- Name: kept_answers; Type: TABLE; Schema: core; Owner: owner
--

CREATE TABLE core.kept_answers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    caller_id uuid NOT NULL,
    person_id uuid,
    session_id uuid,
    request_key text NOT NULL,
    fingerprint bytea NOT NULL,
    new_id uuid NOT NULL,
    entry_id uuid,
    claimed_at timestamp with time zone DEFAULT now() NOT NULL,
    status bigint,
    answer_sealed bytea,
    CONSTRAINT kept_answers_whole CHECK (((status IS NULL) = (answer_sealed IS NULL)))
);

ALTER TABLE ONLY core.kept_answers FORCE ROW LEVEL SECURITY;


ALTER TABLE core.kept_answers OWNER TO owner;

--
-- Name: data_keys; Type: TABLE; Schema: encryption; Owner: owner
--

CREATE TABLE encryption.data_keys (
    org_id uuid NOT NULL,
    version bigint NOT NULL,
    main_key_id text NOT NULL,
    key_wrapped bytea NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT data_keys_wrapped CHECK ((length(key_wrapped) = 40))
);

ALTER TABLE ONLY encryption.data_keys FORCE ROW LEVEL SECURITY;


ALTER TABLE encryption.data_keys OWNER TO owner;

--
-- Name: files; Type: TABLE; Schema: files; Owner: owner
--

CREATE TABLE files.files (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    kind text NOT NULL,
    org_id uuid,
    person_id uuid,
    object_key text NOT NULL,
    media_type text NOT NULL,
    size bigint NOT NULL,
    width bigint NOT NULL,
    height bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT files_owner CHECK (
CASE kind
    WHEN 'org_logo'::text THEN ((org_id IS NOT NULL) AND (person_id IS NULL))
    WHEN 'person_picture'::text THEN ((person_id IS NOT NULL) AND (org_id IS NULL))
    ELSE false
END)
);

ALTER TABLE ONLY files.files FORCE ROW LEVEL SECURITY;


ALTER TABLE files.files OWNER TO owner;

--
-- Name: _private_job_queues; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker._private_job_queues (
    id integer CONSTRAINT job_queues_id_not_null NOT NULL,
    queue_name text CONSTRAINT job_queues_queue_name_not_null1 NOT NULL,
    locked_at timestamp with time zone,
    locked_by text,
    is_available boolean GENERATED ALWAYS AS ((locked_at IS NULL)) STORED CONSTRAINT job_queues_is_available_not_null NOT NULL,
    CONSTRAINT job_queues_queue_name_check CHECK ((length(queue_name) <= 128))
);


ALTER TABLE graphile_worker._private_job_queues OWNER TO owner;

--
-- Name: _private_job_retirements; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker._private_job_retirements (
    id bigint NOT NULL
);


ALTER TABLE graphile_worker._private_job_retirements OWNER TO owner;

--
-- Name: _private_known_crontabs; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker._private_known_crontabs (
    identifier text CONSTRAINT known_crontabs_identifier_not_null NOT NULL,
    known_since timestamp with time zone CONSTRAINT known_crontabs_known_since_not_null NOT NULL,
    last_execution timestamp with time zone
);


ALTER TABLE graphile_worker._private_known_crontabs OWNER TO owner;

--
-- Name: _private_tasks; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker._private_tasks (
    id integer CONSTRAINT tasks_id_not_null NOT NULL,
    identifier text CONSTRAINT tasks_identifier_not_null NOT NULL,
    CONSTRAINT tasks_identifier_check CHECK ((length(identifier) <= 128))
);


ALTER TABLE graphile_worker._private_tasks OWNER TO owner;

--
-- Name: _private_workers; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker._private_workers (
    id text NOT NULL,
    last_heartbeat_at timestamp with time zone NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    metadata jsonb
);


ALTER TABLE graphile_worker._private_workers OWNER TO owner;

--
-- Name: job_queues_id_seq; Type: SEQUENCE; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_job_queues ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME graphile_worker.job_queues_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: jobs; Type: VIEW; Schema: graphile_worker; Owner: owner
--

CREATE VIEW graphile_worker.jobs AS
 SELECT jobs.id,
    job_queues.queue_name,
    tasks.identifier AS task_identifier,
    jobs.priority,
    jobs.run_at,
    jobs.attempts,
    jobs.max_attempts,
    jobs.last_error,
    jobs.created_at,
    jobs.updated_at,
    jobs.key,
    jobs.locked_at,
    jobs.locked_by,
    jobs.revision,
    jobs.flags
   FROM ((graphile_worker._private_jobs jobs
     JOIN graphile_worker._private_tasks tasks ON ((tasks.id = jobs.task_id)))
     LEFT JOIN graphile_worker._private_job_queues job_queues ON ((job_queues.id = jobs.job_queue_id)));


ALTER VIEW graphile_worker.jobs OWNER TO owner;

--
-- Name: jobs_id_seq1; Type: SEQUENCE; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_jobs ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME graphile_worker.jobs_id_seq1
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: migrations; Type: TABLE; Schema: graphile_worker; Owner: owner
--

CREATE TABLE graphile_worker.migrations (
    id integer NOT NULL,
    ts timestamp with time zone DEFAULT now() NOT NULL,
    breaking boolean DEFAULT false NOT NULL
);


ALTER TABLE graphile_worker.migrations OWNER TO owner;

--
-- Name: tasks_id_seq; Type: SEQUENCE; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_tasks ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME graphile_worker.tasks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: agents; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.agents AS
 SELECT org_id,
    agent_id,
    name,
    roles,
    parent_id,
    level,
    sponsors,
    privileges,
    stands,
    refused_because
   FROM identity.list_agents() list_agents(org_id, agent_id, name, roles, parent_id, level, sponsors, privileges, stands, refused_because);


ALTER VIEW identity.agents OWNER TO owner;

--
-- Name: all_accounts; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.all_accounts AS
 SELECT account.id,
    account.kind,
    account.name,
    account.email,
    account.image,
        CASE
            WHEN (account.banned AND COALESCE((account."banExpires" > now()), true)) THEN 'suspended'::text
            WHEN (closing.person_id IS NOT NULL) THEN 'being_erased'::text
            ELSE NULL::text
        END AS refused_because
   FROM (better_auth."user" account
     LEFT JOIN auth.account_closings closing ON ((closing.person_id = account.id)));


ALTER VIEW identity.all_accounts OWNER TO owner;

--
-- Name: all_credentials; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.all_credentials AS
 SELECT keys.id,
    keys.org_id,
        CASE keys.kind
            WHEN 'agent'::text THEN 'own_key'::text
            WHEN 'session'::text THEN 'session_key'::text
            ELSE NULL::text
        END AS credential,
    keys.agent_id,
    keys.person_id,
    keys.signed_in_at,
    keys.session_id,
    NULL::text AS client,
    ((keys.withdrawn_at IS NULL) AND COALESCE((keys.expires_at > now()), true)) AS in_force
   FROM auth.keys
UNION ALL
 SELECT agent_connections.id,
    agent_connections.org_id,
    'oauth_connection'::text AS credential,
    agent_connections.agent_id,
    agent_connections.person_id,
    NULL::timestamp with time zone AS signed_in_at,
    NULL::uuid AS session_id,
    agent_connections.client,
    ((agent_connections.withdrawn_at IS NULL) AND (EXISTS ( SELECT
           FROM auth.products
          WHERE (products.client = agent_connections.client)))) AS in_force
   FROM auth.agent_connections;


ALTER VIEW identity.all_credentials OWNER TO owner;

--
-- Name: all_roles; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.all_roles AS
 SELECT NULL::uuid AS org_id,
    app_roles.name,
    app_roles.privileges
   FROM auth.app_roles
UNION ALL
 SELECT "organizationRole"."organizationId" AS org_id,
    "organizationRole".role AS name,
    ARRAY( SELECT jsonb_array_elements_text((("organizationRole".permission)::jsonb -> 'privilege'::text)) AS jsonb_array_elements_text) AS privileges
   FROM better_auth."organizationRole";


ALTER VIEW identity.all_roles OWNER TO owner;

--
-- Name: all_members; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.all_members AS
 SELECT member."organizationId" AS org_id,
    account.id AS user_id,
    account.kind,
    account.name,
    account.email,
    account.image,
    string_to_array(member.role, ','::text) AS roles,
    member."createdAt" AS joined_at,
        CASE
            WHEN (NOT COALESCE(directory.is_active, (deleted_in.id IS NULL))) THEN 'switched_off'::text
            ELSE account.refused_because
        END AS refused_because,
    ARRAY( SELECT DISTINCT unnest(role.privileges) AS unnest
           FROM identity.all_roles role
          WHERE ((role.name = ANY (string_to_array(member.role, ','::text))) AND ((role.org_id IS NULL) OR (role.org_id = member."organizationId")))) AS privileges
   FROM (((better_auth.member
     JOIN identity.all_accounts account ON ((account.id = member."userId")))
     LEFT JOIN LATERAL ( SELECT bool_or(entry.active) AS is_active
           FROM (better_auth."scimUser" entry
             JOIN better_auth."scimManagedConnection" connection ON (((connection."connectionId" = entry."connectionId") AND (connection."decommissionStartedAt" IS NULL))))
          WHERE ((entry."userId" = account.id) AND (entry."provisioningDomainId" = (member."organizationId")::text))) directory ON (true))
     LEFT JOIN better_auth."scimManagedConnection" deleted_in ON (((deleted_in."connectionId" = member."deletedInDirectory") AND (deleted_in."decommissionStartedAt" IS NULL))));


ALTER VIEW identity.all_members OWNER TO owner;

--
-- Name: all_subscriptions; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.all_subscriptions AS
 SELECT DISTINCT ON ("referenceId") "referenceId" AS org,
    plan,
        CASE
            WHEN (status = 'trialing'::text) THEN 'trial'::text
            WHEN (status = ANY (ARRAY['active'::text, 'past_due'::text])) THEN 'active'::text
            WHEN (status = 'canceled'::text) THEN 'cancelled'::text
            ELSE 'lapsed'::text
        END AS status,
    seats,
    "trialEnd" AS trial_end,
    "periodEnd" AS period_end,
    "cancelAt" AS cancel_at
   FROM better_auth.subscription
  ORDER BY "referenceId", (status = ANY (ARRAY['trialing'::text, 'active'::text, 'past_due'::text])) DESC, "periodEnd" DESC NULLS LAST;


ALTER VIEW identity.all_subscriptions OWNER TO owner;

--
-- Name: company_sign_ins; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.company_sign_ins WITH (security_barrier='true') AS
 SELECT caller.org_id,
    provider.id,
    provider.domain,
    (provider."domainVerified" IS TRUE) AS domain_verified,
        CASE
            WHEN (provider."samlConfig" IS NULL) THEN 'oidc'::text
            ELSE 'saml'::text
        END AS kind
   FROM (( SELECT caller_1.org_id
           FROM identity.caller() caller_1(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) caller
     JOIN better_auth."ssoProvider" provider ON ((provider."organizationId" = (caller.org_id)::text)));


ALTER VIEW identity.company_sign_ins OWNER TO owner;

--
-- Name: directories; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.directories WITH (security_barrier='true') AS
 SELECT caller.org_id,
    directory.id
   FROM (( SELECT caller_1.org_id
           FROM identity.caller() caller_1(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) caller
     JOIN better_auth."scimManagedConnection" directory ON (((directory."provisioningDomainId" = (caller.org_id)::text) AND (directory."decommissionedAt" IS NULL))));


ALTER VIEW identity.directories OWNER TO owner;

--
-- Name: invitations; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.invitations WITH (security_barrier='true') AS
 SELECT "organizationId" AS org_id,
    id,
    email,
    role,
    "inviterId" AS invited_by,
    "expiresAt" AS expires_at
   FROM better_auth.invitation
  WHERE ((status = 'pending'::text) AND ("organizationId" = ( SELECT caller.org_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


ALTER VIEW identity.invitations OWNER TO owner;

--
-- Name: keys; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.keys WITH (security_barrier='true') AS
 SELECT key.org_id,
    key.id,
    key.kind,
    issued.start,
    key.agent_id,
    key.person_id,
    key.created_at,
    key.expires_at,
    key.withdrawn_at
   FROM (auth.keys key
     LEFT JOIN better_auth.apikey issued ON ((issued.id = key.library_key_id)))
  WHERE (key.org_id = ( SELECT caller.org_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)));


ALTER VIEW identity.keys OWNER TO owner;

--
-- Name: members; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.members WITH (security_barrier='true') AS
 SELECT org_id,
    user_id,
    kind,
    name,
    email,
    image,
    roles,
    joined_at,
        CASE
            WHEN (kind = 'person'::text) THEN (refused_because IS NULL)
            ELSE NULL::boolean
        END AS stands
   FROM identity.all_members
  WHERE (org_id = ( SELECT caller.org_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)));


ALTER VIEW identity.members OWNER TO owner;

--
-- Name: orgs; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.orgs WITH (security_barrier='true') AS
 SELECT org.id,
    org.slug AS key,
    org.name,
    org.logo,
    org."requireSecondFactor" AS second_factor_required,
    closing.closed_at
   FROM (better_auth.organization org
     LEFT JOIN auth.org_closings closing ON ((closing.org_id = org.id)))
  WHERE (org.id = ( SELECT caller.org_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)));


ALTER VIEW identity.orgs OWNER TO owner;

--
-- Name: roles; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.roles WITH (security_barrier='true') AS
 SELECT org_id,
    name,
    privileges
   FROM identity.all_roles
  WHERE ((org_id IS NULL) OR (org_id = ( SELECT caller.org_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


ALTER VIEW identity.roles OWNER TO owner;

--
-- Name: subscriptions; Type: VIEW; Schema: identity; Owner: owner
--

CREATE VIEW identity.subscriptions WITH (security_barrier='true') AS
 SELECT (org)::uuid AS org_id,
    plan,
    status,
    seats,
    trial_end,
    period_end,
    cancel_at
   FROM identity.all_subscriptions subscription
  WHERE (org = ( SELECT (caller.org_id)::text AS org_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)));


ALTER VIEW identity.subscriptions OWNER TO owner;

--
-- Name: accounts; Type: TABLE; Schema: integrations; Owner: owner
--

CREATE TABLE integrations.accounts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    name text NOT NULL,
    address text NOT NULL,
    secret_sealed bytea NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY integrations.accounts FORCE ROW LEVEL SECURITY;


ALTER TABLE integrations.accounts OWNER TO owner;

--
-- Name: github_links; Type: TABLE; Schema: integrations; Owner: owner
--

CREATE TABLE integrations.github_links (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    installation_id bigint NOT NULL,
    repository_id bigint NOT NULL,
    branch text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY integrations.github_links FORCE ROW LEVEL SECURITY;


ALTER TABLE integrations.github_links OWNER TO owner;

--
-- Name: _sqlx_migrations; Type: TABLE; Schema: public; Owner: owner
--

CREATE TABLE public._sqlx_migrations (
    version bigint NOT NULL,
    description text NOT NULL,
    installed_on timestamp with time zone DEFAULT now() NOT NULL,
    success boolean NOT NULL,
    checksum bytea NOT NULL,
    execution_time bigint NOT NULL
);


ALTER TABLE public._sqlx_migrations OWNER TO owner;

--
-- Name: controller_contacts; Type: TABLE; Schema: work; Owner: owner
--

CREATE TABLE work.controller_contacts (
    org_id uuid NOT NULL,
    connection_id uuid NOT NULL,
    last_heard_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY work.controller_contacts FORCE ROW LEVEL SECURITY;


ALTER TABLE work.controller_contacts OWNER TO owner;

--
-- Name: sessions; Type: TABLE; Schema: work; Owner: owner
--

CREATE TABLE work.sessions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    created_by uuid NOT NULL,
    signed_in_at timestamp with time zone NOT NULL,
    agent_id uuid NOT NULL,
    connection_id uuid NOT NULL,
    prompt_sealed bytea NOT NULL,
    deadline_at timestamp with time zone NOT NULL,
    status text DEFAULT 'dispatched'::text NOT NULL,
    exit_reason text,
    session_ref text,
    stop_requested_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    started_at timestamp with time zone,
    ended_at timestamp with time zone,
    CONSTRAINT sessions_ended CHECK ((num_nonnulls(exit_reason, ended_at) =
CASE
    WHEN (status = 'ended'::text) THEN 2
    ELSE 0
END)),
    CONSTRAINT sessions_exit_reason CHECK ((exit_reason = ANY (ARRAY['finished'::text, 'stopped_by_person'::text, 'stopped_by_org'::text, 'stopped_at_limit'::text, 'failed_to_start'::text, 'failed'::text, 'outcome_unknown'::text]))),
    CONSTRAINT sessions_status CHECK ((status = ANY (ARRAY['dispatched'::text, 'launching'::text, 'running'::text, 'ended'::text])))
);

ALTER TABLE ONLY work.sessions FORCE ROW LEVEL SECURITY;


ALTER TABLE work.sessions OWNER TO owner;

--
-- Name: subjects subjects_once; Type: CONSTRAINT; Schema: analytics; Owner: owner
--

ALTER TABLE ONLY analytics.subjects
    ADD CONSTRAINT subjects_once UNIQUE NULLS NOT DISTINCT (org_id, person_id);


--
-- Name: subjects subjects_pkey; Type: CONSTRAINT; Schema: analytics; Owner: owner
--

ALTER TABLE ONLY analytics.subjects
    ADD CONSTRAINT subjects_pkey PRIMARY KEY (id);


--
-- Name: entries entries_follows; Type: CONSTRAINT; Schema: audit; Owner: owner
--

ALTER TABLE ONLY audit.entries
    ADD CONSTRAINT entries_follows UNIQUE (follows);


--
-- Name: entries entries_pkey; Type: CONSTRAINT; Schema: audit; Owner: owner
--

ALTER TABLE ONLY audit.entries
    ADD CONSTRAINT entries_pkey PRIMARY KEY (id);


--
-- Name: account_closings account_closings_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.account_closings
    ADD CONSTRAINT account_closings_pkey PRIMARY KEY (person_id);


--
-- Name: agent_connections agent_connections_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_connections
    ADD CONSTRAINT agent_connections_pkey PRIMARY KEY (id);


--
-- Name: agent_places agent_places_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_places
    ADD CONSTRAINT agent_places_pkey PRIMARY KEY (org_id, agent_id);


--
-- Name: agent_privileges agent_privileges_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_privileges
    ADD CONSTRAINT agent_privileges_pkey PRIMARY KEY (org_id, agent_id, privilege);


--
-- Name: agent_restrictions agent_restrictions_once; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_restrictions
    ADD CONSTRAINT agent_restrictions_once UNIQUE NULLS NOT DISTINCT (org_id, agent_id, privilege, tool, set_as);


--
-- Name: agent_restrictions agent_restrictions_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_restrictions
    ADD CONSTRAINT agent_restrictions_pkey PRIMARY KEY (id);


--
-- Name: agent_sponsors agent_sponsors_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_sponsors
    ADD CONSTRAINT agent_sponsors_pkey PRIMARY KEY (org_id, agent_id, person_id);


--
-- Name: agent_suspensions agent_suspensions_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_suspensions
    ADD CONSTRAINT agent_suspensions_pkey PRIMARY KEY (org_id, agent_id, set_as);


--
-- Name: agents agents_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agents
    ADD CONSTRAINT agents_pkey PRIMARY KEY (id);


--
-- Name: app_limits app_limits_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.app_limits
    ADD CONSTRAINT app_limits_pkey PRIMARY KEY (name);


--
-- Name: app_roles app_roles_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.app_roles
    ADD CONSTRAINT app_roles_pkey PRIMARY KEY (name);


--
-- Name: exports exports_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.exports
    ADD CONSTRAINT exports_pkey PRIMARY KEY (id);


--
-- Name: keys keys_library_key; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.keys
    ADD CONSTRAINT keys_library_key UNIQUE (library_key_id);


--
-- Name: keys keys_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.keys
    ADD CONSTRAINT keys_pkey PRIMARY KEY (id);


--
-- Name: org_closings org_closings_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.org_closings
    ADD CONSTRAINT org_closings_pkey PRIMARY KEY (org_id);


--
-- Name: org_stops org_stops_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.org_stops
    ADD CONSTRAINT org_stops_pkey PRIMARY KEY (id);


--
-- Name: products products_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.products
    ADD CONSTRAINT products_pkey PRIMARY KEY (client);


--
-- Name: removals removals_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.removals
    ADD CONSTRAINT removals_pkey PRIMARY KEY (id);


--
-- Name: sensitive_privileges sensitive_privileges_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.sensitive_privileges
    ADD CONSTRAINT sensitive_privileges_pkey PRIMARY KEY (name);


--
-- Name: tool_grants tool_grants_once; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.tool_grants
    ADD CONSTRAINT tool_grants_once UNIQUE NULLS NOT DISTINCT (org_id, agent_id, role, tool);


--
-- Name: tool_grants tool_grants_pkey; Type: CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.tool_grants
    ADD CONSTRAINT tool_grants_pkey PRIMARY KEY (id);


--
-- Name: account account_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.account
    ADD CONSTRAINT account_pkey PRIMARY KEY (id);


--
-- Name: apikey apikey_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.apikey
    ADD CONSTRAINT apikey_pkey PRIMARY KEY (id);


--
-- Name: deviceCode deviceCode_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."deviceCode"
    ADD CONSTRAINT "deviceCode_pkey" PRIMARY KEY (id);


--
-- Name: invitation invitation_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.invitation
    ADD CONSTRAINT invitation_pkey PRIMARY KEY (id);


--
-- Name: jwks jwks_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.jwks
    ADD CONSTRAINT jwks_pkey PRIMARY KEY (id);


--
-- Name: member member_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.member
    ADD CONSTRAINT member_pkey PRIMARY KEY (id);


--
-- Name: oauthAccessToken oauthAccessToken_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthAccessToken"
    ADD CONSTRAINT "oauthAccessToken_pkey" PRIMARY KEY (id);


--
-- Name: oauthAccessToken oauthAccessToken_token_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthAccessToken"
    ADD CONSTRAINT "oauthAccessToken_token_key" UNIQUE (token);


--
-- Name: oauthClientAssertion oauthClientAssertion_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClientAssertion"
    ADD CONSTRAINT "oauthClientAssertion_pkey" PRIMARY KEY (id);


--
-- Name: oauthClientResource oauthClientResource_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClientResource"
    ADD CONSTRAINT "oauthClientResource_pkey" PRIMARY KEY (id);


--
-- Name: oauthClient oauthClient_clientId_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClient"
    ADD CONSTRAINT "oauthClient_clientId_key" UNIQUE ("clientId");


--
-- Name: oauthClient oauthClient_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClient"
    ADD CONSTRAINT "oauthClient_pkey" PRIMARY KEY (id);


--
-- Name: oauthConsent oauthConsent_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthConsent"
    ADD CONSTRAINT "oauthConsent_pkey" PRIMARY KEY (id);


--
-- Name: oauthRefreshToken oauthRefreshToken_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthRefreshToken"
    ADD CONSTRAINT "oauthRefreshToken_pkey" PRIMARY KEY (id);


--
-- Name: oauthRefreshToken oauthRefreshToken_token_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthRefreshToken"
    ADD CONSTRAINT "oauthRefreshToken_token_key" UNIQUE (token);


--
-- Name: oauthResource oauthResource_identifier_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthResource"
    ADD CONSTRAINT "oauthResource_identifier_key" UNIQUE (identifier);


--
-- Name: oauthResource oauthResource_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthResource"
    ADD CONSTRAINT "oauthResource_pkey" PRIMARY KEY (id);


--
-- Name: organizationRole organizationRole_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."organizationRole"
    ADD CONSTRAINT "organizationRole_pkey" PRIMARY KEY (id);


--
-- Name: organization organization_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.organization
    ADD CONSTRAINT organization_pkey PRIMARY KEY (id);


--
-- Name: organization organization_slug_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.organization
    ADD CONSTRAINT organization_slug_key UNIQUE (slug);


--
-- Name: passkey passkey_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.passkey
    ADD CONSTRAINT passkey_pkey PRIMARY KEY (id);


--
-- Name: rateLimit rateLimit_key_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."rateLimit"
    ADD CONSTRAINT "rateLimit_key_key" UNIQUE (key);


--
-- Name: rateLimit rateLimit_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."rateLimit"
    ADD CONSTRAINT "rateLimit_pkey" PRIMARY KEY (id);


--
-- Name: scimConnectionBinding scimConnectionBinding_connectionKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimConnectionBinding"
    ADD CONSTRAINT "scimConnectionBinding_connectionKey_key" UNIQUE ("connectionKey");


--
-- Name: scimConnectionBinding scimConnectionBinding_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimConnectionBinding"
    ADD CONSTRAINT "scimConnectionBinding_pkey" PRIMARY KEY (id);


--
-- Name: scimGroupMember scimGroupMember_membershipKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroupMember"
    ADD CONSTRAINT "scimGroupMember_membershipKey_key" UNIQUE ("membershipKey");


--
-- Name: scimGroupMember scimGroupMember_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroupMember"
    ADD CONSTRAINT "scimGroupMember_pkey" PRIMARY KEY (id);


--
-- Name: scimGroup scimGroup_displayNameKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroup"
    ADD CONSTRAINT "scimGroup_displayNameKey_key" UNIQUE ("displayNameKey");


--
-- Name: scimGroup scimGroup_externalIdKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroup"
    ADD CONSTRAINT "scimGroup_externalIdKey_key" UNIQUE ("externalIdKey");


--
-- Name: scimGroup scimGroup_orderKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroup"
    ADD CONSTRAINT "scimGroup_orderKey_key" UNIQUE ("orderKey");


--
-- Name: scimGroup scimGroup_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroup"
    ADD CONSTRAINT "scimGroup_pkey" PRIMARY KEY (id);


--
-- Name: scimIdentityTombstone scimIdentityTombstone_externalIdKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimIdentityTombstone"
    ADD CONSTRAINT "scimIdentityTombstone_externalIdKey_key" UNIQUE ("externalIdKey");


--
-- Name: scimIdentityTombstone scimIdentityTombstone_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimIdentityTombstone"
    ADD CONSTRAINT "scimIdentityTombstone_pkey" PRIMARY KEY (id);


--
-- Name: scimManagedConnectionEvent scimManagedConnectionEvent_eventKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedConnectionEvent"
    ADD CONSTRAINT "scimManagedConnectionEvent_eventKey_key" UNIQUE ("eventKey");


--
-- Name: scimManagedConnectionEvent scimManagedConnectionEvent_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedConnectionEvent"
    ADD CONSTRAINT "scimManagedConnectionEvent_pkey" PRIMARY KEY (id);


--
-- Name: scimManagedConnection scimManagedConnection_connectionId_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedConnection"
    ADD CONSTRAINT "scimManagedConnection_connectionId_key" UNIQUE ("connectionId");


--
-- Name: scimManagedConnection scimManagedConnection_creationRequestId_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedConnection"
    ADD CONSTRAINT "scimManagedConnection_creationRequestId_key" UNIQUE ("creationRequestId");


--
-- Name: scimManagedConnection scimManagedConnection_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedConnection"
    ADD CONSTRAINT "scimManagedConnection_pkey" PRIMARY KEY (id);


--
-- Name: scimManagedCredential scimManagedCredential_activeSlotKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedCredential"
    ADD CONSTRAINT "scimManagedCredential_activeSlotKey_key" UNIQUE ("activeSlotKey");


--
-- Name: scimManagedCredential scimManagedCredential_credentialId_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedCredential"
    ADD CONSTRAINT "scimManagedCredential_credentialId_key" UNIQUE ("credentialId");


--
-- Name: scimManagedCredential scimManagedCredential_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedCredential"
    ADD CONSTRAINT "scimManagedCredential_pkey" PRIMARY KEY (id);


--
-- Name: scimProjectionGrant scimProjectionGrant_grantKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimProjectionGrant"
    ADD CONSTRAINT "scimProjectionGrant_grantKey_key" UNIQUE ("grantKey");


--
-- Name: scimProjectionGrant scimProjectionGrant_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimProjectionGrant"
    ADD CONSTRAINT "scimProjectionGrant_pkey" PRIMARY KEY (id);


--
-- Name: scimSubject scimSubject_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimSubject"
    ADD CONSTRAINT "scimSubject_pkey" PRIMARY KEY (id);


--
-- Name: scimSubject scimSubject_userId_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimSubject"
    ADD CONSTRAINT "scimSubject_userId_key" UNIQUE ("userId");


--
-- Name: scimUser scimUser_connectionUserKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimUser"
    ADD CONSTRAINT "scimUser_connectionUserKey_key" UNIQUE ("connectionUserKey");


--
-- Name: scimUser scimUser_externalIdKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimUser"
    ADD CONSTRAINT "scimUser_externalIdKey_key" UNIQUE ("externalIdKey");


--
-- Name: scimUser scimUser_orderKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimUser"
    ADD CONSTRAINT "scimUser_orderKey_key" UNIQUE ("orderKey");


--
-- Name: scimUser scimUser_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimUser"
    ADD CONSTRAINT "scimUser_pkey" PRIMARY KEY (id);


--
-- Name: scimUser scimUser_userNameKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimUser"
    ADD CONSTRAINT "scimUser_userNameKey_key" UNIQUE ("userNameKey");


--
-- Name: session session_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.session
    ADD CONSTRAINT session_pkey PRIMARY KEY (id);


--
-- Name: session session_token_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.session
    ADD CONSTRAINT session_token_key UNIQUE (token);


--
-- Name: ssoProvider ssoProvider_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."ssoProvider"
    ADD CONSTRAINT "ssoProvider_pkey" PRIMARY KEY (id);


--
-- Name: ssoProvider ssoProvider_providerId_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."ssoProvider"
    ADD CONSTRAINT "ssoProvider_providerId_key" UNIQUE ("providerId");


--
-- Name: subscription subscription_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.subscription
    ADD CONSTRAINT subscription_pkey PRIMARY KEY (id);


--
-- Name: teamMember teamMember_membershipKey_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."teamMember"
    ADD CONSTRAINT "teamMember_membershipKey_key" UNIQUE ("membershipKey");


--
-- Name: teamMember teamMember_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."teamMember"
    ADD CONSTRAINT "teamMember_pkey" PRIMARY KEY (id);


--
-- Name: team team_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.team
    ADD CONSTRAINT team_pkey PRIMARY KEY (id);


--
-- Name: twoFactor twoFactor_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."twoFactor"
    ADD CONSTRAINT "twoFactor_pkey" PRIMARY KEY (id);


--
-- Name: user user_email_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."user"
    ADD CONSTRAINT user_email_key UNIQUE (email);


--
-- Name: user user_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."user"
    ADD CONSTRAINT user_pkey PRIMARY KEY (id);


--
-- Name: user user_username_key; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."user"
    ADD CONSTRAINT user_username_key UNIQUE (username);


--
-- Name: verification verification_pkey; Type: CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.verification
    ADD CONSTRAINT verification_pkey PRIMARY KEY (id);


--
-- Name: plan_limits plan_limits_pkey; Type: CONSTRAINT; Schema: billing; Owner: owner
--

ALTER TABLE ONLY billing.plan_limits
    ADD CONSTRAINT plan_limits_pkey PRIMARY KEY (plan);


--
-- Name: announcements announcements_pkey; Type: CONSTRAINT; Schema: core; Owner: owner
--

ALTER TABLE ONLY core.announcements
    ADD CONSTRAINT announcements_pkey PRIMARY KEY (only_row);


--
-- Name: app_settings app_settings_pkey; Type: CONSTRAINT; Schema: core; Owner: owner
--

ALTER TABLE ONLY core.app_settings
    ADD CONSTRAINT app_settings_pkey PRIMARY KEY (only_row);


--
-- Name: call_counts call_counts_pkey; Type: CONSTRAINT; Schema: core; Owner: owner
--

ALTER TABLE ONLY core.call_counts
    ADD CONSTRAINT call_counts_pkey PRIMARY KEY (key);


--
-- Name: kept_answers kept_answers_pkey; Type: CONSTRAINT; Schema: core; Owner: owner
--

ALTER TABLE ONLY core.kept_answers
    ADD CONSTRAINT kept_answers_pkey PRIMARY KEY (id);


--
-- Name: kept_answers kept_answers_request; Type: CONSTRAINT; Schema: core; Owner: owner
--

ALTER TABLE ONLY core.kept_answers
    ADD CONSTRAINT kept_answers_request UNIQUE NULLS NOT DISTINCT (org_id, caller_id, person_id, session_id, request_key);


--
-- Name: data_keys data_keys_pkey; Type: CONSTRAINT; Schema: encryption; Owner: owner
--

ALTER TABLE ONLY encryption.data_keys
    ADD CONSTRAINT data_keys_pkey PRIMARY KEY (org_id, version);


--
-- Name: files files_of_org; Type: CONSTRAINT; Schema: files; Owner: owner
--

ALTER TABLE ONLY files.files
    ADD CONSTRAINT files_of_org UNIQUE (org_id, kind);


--
-- Name: files files_of_person; Type: CONSTRAINT; Schema: files; Owner: owner
--

ALTER TABLE ONLY files.files
    ADD CONSTRAINT files_of_person UNIQUE (person_id, kind);


--
-- Name: files files_pkey; Type: CONSTRAINT; Schema: files; Owner: owner
--

ALTER TABLE ONLY files.files
    ADD CONSTRAINT files_pkey PRIMARY KEY (id);


--
-- Name: _private_job_retirements _private_job_retirements_pkey; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_job_retirements
    ADD CONSTRAINT _private_job_retirements_pkey PRIMARY KEY (id);


--
-- Name: _private_workers _private_workers_pkey; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_workers
    ADD CONSTRAINT _private_workers_pkey PRIMARY KEY (id);


--
-- Name: _private_job_queues job_queues_pkey1; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_job_queues
    ADD CONSTRAINT job_queues_pkey1 PRIMARY KEY (id);


--
-- Name: _private_job_queues job_queues_queue_name_key; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_job_queues
    ADD CONSTRAINT job_queues_queue_name_key UNIQUE (queue_name);


--
-- Name: _private_jobs jobs_key_key1; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_jobs
    ADD CONSTRAINT jobs_key_key1 UNIQUE (key);


--
-- Name: _private_jobs jobs_pkey1; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_jobs
    ADD CONSTRAINT jobs_pkey1 PRIMARY KEY (id);


--
-- Name: _private_known_crontabs known_crontabs_pkey; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_known_crontabs
    ADD CONSTRAINT known_crontabs_pkey PRIMARY KEY (identifier);


--
-- Name: migrations migrations_pkey; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker.migrations
    ADD CONSTRAINT migrations_pkey PRIMARY KEY (id);


--
-- Name: _private_tasks tasks_identifier_key; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_tasks
    ADD CONSTRAINT tasks_identifier_key UNIQUE (identifier);


--
-- Name: _private_tasks tasks_pkey; Type: CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_tasks
    ADD CONSTRAINT tasks_pkey PRIMARY KEY (id);


--
-- Name: accounts accounts_name; Type: CONSTRAINT; Schema: integrations; Owner: owner
--

ALTER TABLE ONLY integrations.accounts
    ADD CONSTRAINT accounts_name UNIQUE (org_id, name);


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: integrations; Owner: owner
--

ALTER TABLE ONLY integrations.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);


--
-- Name: github_links github_links_pkey; Type: CONSTRAINT; Schema: integrations; Owner: owner
--

ALTER TABLE ONLY integrations.github_links
    ADD CONSTRAINT github_links_pkey PRIMARY KEY (id);


--
-- Name: github_links github_links_repository; Type: CONSTRAINT; Schema: integrations; Owner: owner
--

ALTER TABLE ONLY integrations.github_links
    ADD CONSTRAINT github_links_repository UNIQUE (org_id, repository_id);


--
-- Name: _sqlx_migrations _sqlx_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: owner
--

ALTER TABLE ONLY public._sqlx_migrations
    ADD CONSTRAINT _sqlx_migrations_pkey PRIMARY KEY (version);


--
-- Name: controller_contacts controller_contacts_pkey; Type: CONSTRAINT; Schema: work; Owner: owner
--

ALTER TABLE ONLY work.controller_contacts
    ADD CONSTRAINT controller_contacts_pkey PRIMARY KEY (org_id, connection_id);


--
-- Name: sessions sessions_pkey; Type: CONSTRAINT; Schema: work; Owner: owner
--

ALTER TABLE ONLY work.sessions
    ADD CONSTRAINT sessions_pkey PRIMARY KEY (id);


--
-- Name: entries_of_org; Type: INDEX; Schema: audit; Owner: owner
--

CREATE INDEX entries_of_org ON audit.entries USING btree (org_id, created_at, id);


--
-- Name: entries_of_person; Type: INDEX; Schema: audit; Owner: owner
--

CREATE INDEX entries_of_person ON audit.entries USING btree (person_id, created_at, id) WHERE (person_id IS NOT NULL);


--
-- Name: agent_connections_of_agent; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX agent_connections_of_agent ON auth.agent_connections USING btree (org_id, agent_id);


--
-- Name: agent_places_of_agent; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX agent_places_of_agent ON auth.agent_places USING btree (agent_id);


--
-- Name: agents_of_parent; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX agents_of_parent ON auth.agents USING btree (parent_id);


--
-- Name: exports_of_org; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX exports_of_org ON auth.exports USING btree (org_id, requested_by);


--
-- Name: exports_of_person; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX exports_of_person ON auth.exports USING btree (person_id);


--
-- Name: keys_of_agent; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX keys_of_agent ON auth.keys USING btree (org_id, agent_id);


--
-- Name: keys_of_session; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX keys_of_session ON auth.keys USING btree (session_id);


--
-- Name: org_stops_of_org; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX org_stops_of_org ON auth.org_stops USING btree (org_id, stopped_at);


--
-- Name: org_stops_one_in_force; Type: INDEX; Schema: auth; Owner: owner
--

CREATE UNIQUE INDEX org_stops_one_in_force ON auth.org_stops USING btree (org_id) WHERE (lifted_at IS NULL);


--
-- Name: removals_of_org; Type: INDEX; Schema: auth; Owner: owner
--

CREATE INDEX removals_of_org ON auth.removals USING btree (org_id);


--
-- Name: account_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "account_userId_idx" ON better_auth.account USING btree ("userId");


--
-- Name: apikey_configId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "apikey_configId_idx" ON better_auth.apikey USING btree ("configId");


--
-- Name: apikey_key_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX apikey_key_idx ON better_auth.apikey USING btree (key);


--
-- Name: apikey_referenceId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "apikey_referenceId_idx" ON better_auth.apikey USING btree ("referenceId");


--
-- Name: deviceCode_deviceCode_uidx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE UNIQUE INDEX "deviceCode_deviceCode_uidx" ON better_auth."deviceCode" USING btree ("deviceCode");


--
-- Name: deviceCode_userCode_uidx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE UNIQUE INDEX "deviceCode_userCode_uidx" ON better_auth."deviceCode" USING btree ("userCode");


--
-- Name: invitation_email_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX invitation_email_idx ON better_auth.invitation USING btree (email);


--
-- Name: invitation_organizationId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "invitation_organizationId_idx" ON better_auth.invitation USING btree ("organizationId");


--
-- Name: member_organizationId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "member_organizationId_idx" ON better_auth.member USING btree ("organizationId");


--
-- Name: member_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "member_userId_idx" ON better_auth.member USING btree ("userId");


--
-- Name: oauthAccessToken_authorizationCodeId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthAccessToken_authorizationCodeId_idx" ON better_auth."oauthAccessToken" USING btree ("authorizationCodeId");


--
-- Name: oauthAccessToken_clientId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthAccessToken_clientId_idx" ON better_auth."oauthAccessToken" USING btree ("clientId");


--
-- Name: oauthAccessToken_grantId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthAccessToken_grantId_idx" ON better_auth."oauthAccessToken" USING btree ("grantId");


--
-- Name: oauthAccessToken_refreshId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthAccessToken_refreshId_idx" ON better_auth."oauthAccessToken" USING btree ("refreshId");


--
-- Name: oauthAccessToken_sessionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthAccessToken_sessionId_idx" ON better_auth."oauthAccessToken" USING btree ("sessionId");


--
-- Name: oauthAccessToken_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthAccessToken_userId_idx" ON better_auth."oauthAccessToken" USING btree ("userId");


--
-- Name: oauthClientResource_clientId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthClientResource_clientId_idx" ON better_auth."oauthClientResource" USING btree ("clientId");


--
-- Name: oauthClientResource_clientId_resourceId_uidx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE UNIQUE INDEX "oauthClientResource_clientId_resourceId_uidx" ON better_auth."oauthClientResource" USING btree ("clientId", "resourceId");


--
-- Name: oauthClientResource_resourceId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthClientResource_resourceId_idx" ON better_auth."oauthClientResource" USING btree ("resourceId");


--
-- Name: oauthClient_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthClient_userId_idx" ON better_auth."oauthClient" USING btree ("userId");


--
-- Name: oauthConsent_clientId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthConsent_clientId_idx" ON better_auth."oauthConsent" USING btree ("clientId");


--
-- Name: oauthConsent_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthConsent_userId_idx" ON better_auth."oauthConsent" USING btree ("userId");


--
-- Name: oauthRefreshToken_authorizationCodeId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthRefreshToken_authorizationCodeId_idx" ON better_auth."oauthRefreshToken" USING btree ("authorizationCodeId");


--
-- Name: oauthRefreshToken_clientId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthRefreshToken_clientId_idx" ON better_auth."oauthRefreshToken" USING btree ("clientId");


--
-- Name: oauthRefreshToken_sessionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthRefreshToken_sessionId_idx" ON better_auth."oauthRefreshToken" USING btree ("sessionId");


--
-- Name: oauthRefreshToken_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "oauthRefreshToken_userId_idx" ON better_auth."oauthRefreshToken" USING btree ("userId");


--
-- Name: one_membership_for_each_account; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE UNIQUE INDEX one_membership_for_each_account ON better_auth.member USING btree ("organizationId", "userId");


--
-- Name: one_role_for_each_name; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE UNIQUE INDEX one_role_for_each_name ON better_auth."organizationRole" USING btree ("organizationId", role);


--
-- Name: organizationRole_organizationId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "organizationRole_organizationId_idx" ON better_auth."organizationRole" USING btree ("organizationId");


--
-- Name: organizationRole_role_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "organizationRole_role_idx" ON better_auth."organizationRole" USING btree (role);


--
-- Name: passkey_credentialID_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "passkey_credentialID_idx" ON better_auth.passkey USING btree ("credentialID");


--
-- Name: passkey_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "passkey_userId_idx" ON better_auth.passkey USING btree ("userId");


--
-- Name: scimConnectionBinding_connectionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimConnectionBinding_connectionId_idx" ON better_auth."scimConnectionBinding" USING btree ("connectionId");


--
-- Name: scimGroupMember_connectionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimGroupMember_connectionId_idx" ON better_auth."scimGroupMember" USING btree ("connectionId");


--
-- Name: scimGroupMember_groupId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimGroupMember_groupId_idx" ON better_auth."scimGroupMember" USING btree ("groupId");


--
-- Name: scimGroupMember_scimUserId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimGroupMember_scimUserId_idx" ON better_auth."scimGroupMember" USING btree ("scimUserId");


--
-- Name: scimGroup_connectionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimGroup_connectionId_idx" ON better_auth."scimGroup" USING btree ("connectionId");


--
-- Name: scimGroup_provisioningDomainId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimGroup_provisioningDomainId_idx" ON better_auth."scimGroup" USING btree ("provisioningDomainId");


--
-- Name: scimIdentityTombstone_connectionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimIdentityTombstone_connectionId_idx" ON better_auth."scimIdentityTombstone" USING btree ("connectionId");


--
-- Name: scimIdentityTombstone_provisioningDomainId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimIdentityTombstone_provisioningDomainId_idx" ON better_auth."scimIdentityTombstone" USING btree ("provisioningDomainId");


--
-- Name: scimIdentityTombstone_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimIdentityTombstone_userId_idx" ON better_auth."scimIdentityTombstone" USING btree ("userId");


--
-- Name: scimManagedConnectionEvent_connectionRecordId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimManagedConnectionEvent_connectionRecordId_idx" ON better_auth."scimManagedConnectionEvent" USING btree ("connectionRecordId");


--
-- Name: scimManagedConnection_provisioningDomainId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimManagedConnection_provisioningDomainId_idx" ON better_auth."scimManagedConnection" USING btree ("provisioningDomainId");


--
-- Name: scimManagedCredential_connectionRecordId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimManagedCredential_connectionRecordId_idx" ON better_auth."scimManagedCredential" USING btree ("connectionRecordId");


--
-- Name: scimProjectionGrant_connectionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimProjectionGrant_connectionId_idx" ON better_auth."scimProjectionGrant" USING btree ("connectionId");


--
-- Name: scimProjectionGrant_provisioningDomainId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimProjectionGrant_provisioningDomainId_idx" ON better_auth."scimProjectionGrant" USING btree ("provisioningDomainId");


--
-- Name: scimProjectionGrant_scimUserId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimProjectionGrant_scimUserId_idx" ON better_auth."scimProjectionGrant" USING btree ("scimUserId");


--
-- Name: scimProjectionGrant_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimProjectionGrant_userId_idx" ON better_auth."scimProjectionGrant" USING btree ("userId");


--
-- Name: scimSubject_profileSourceId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimSubject_profileSourceId_idx" ON better_auth."scimSubject" USING btree ("profileSourceId");


--
-- Name: scimUser_connectionId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimUser_connectionId_idx" ON better_auth."scimUser" USING btree ("connectionId");


--
-- Name: scimUser_provisioningDomainId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimUser_provisioningDomainId_idx" ON better_auth."scimUser" USING btree ("provisioningDomainId");


--
-- Name: scimUser_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "scimUser_userId_idx" ON better_auth."scimUser" USING btree ("userId");


--
-- Name: session_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "session_userId_idx" ON better_auth.session USING btree ("userId");


--
-- Name: subscriptions_of_org; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX subscriptions_of_org ON better_auth.subscription USING btree ("referenceId");


--
-- Name: teamMember_teamId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "teamMember_teamId_idx" ON better_auth."teamMember" USING btree ("teamId");


--
-- Name: teamMember_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "teamMember_userId_idx" ON better_auth."teamMember" USING btree ("userId");


--
-- Name: team_organizationId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "team_organizationId_idx" ON better_auth.team USING btree ("organizationId");


--
-- Name: twoFactor_secret_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "twoFactor_secret_idx" ON better_auth."twoFactor" USING btree (secret);


--
-- Name: twoFactor_userId_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX "twoFactor_userId_idx" ON better_auth."twoFactor" USING btree ("userId");


--
-- Name: verification_identifier_idx; Type: INDEX; Schema: better_auth; Owner: owner
--

CREATE INDEX verification_identifier_idx ON better_auth.verification USING btree (identifier);


--
-- Name: _private_workers_last_heartbeat_at_idx; Type: INDEX; Schema: graphile_worker; Owner: owner
--

CREATE INDEX _private_workers_last_heartbeat_at_idx ON graphile_worker._private_workers USING btree (last_heartbeat_at);


--
-- Name: jobs_main_index; Type: INDEX; Schema: graphile_worker; Owner: owner
--

CREATE INDEX jobs_main_index ON graphile_worker._private_jobs USING btree (priority, run_at) INCLUDE (id, task_id, job_queue_id) WHERE (is_available = true);


--
-- Name: jobs_no_queue_index; Type: INDEX; Schema: graphile_worker; Owner: owner
--

CREATE INDEX jobs_no_queue_index ON graphile_worker._private_jobs USING btree (priority, run_at) INCLUDE (id, task_id) WHERE ((is_available = true) AND (job_queue_id IS NULL));


--
-- Name: sessions_of_connection; Type: INDEX; Schema: work; Owner: owner
--

CREATE INDEX sessions_of_connection ON work.sessions USING btree (org_id, connection_id) WHERE (status <> 'ended'::text);


--
-- Name: sessions_of_org; Type: INDEX; Schema: work; Owner: owner
--

CREATE INDEX sessions_of_org ON work.sessions USING btree (org_id, created_at, id);


--
-- Name: entries announce; Type: TRIGGER; Schema: audit; Owner: owner
--

CREATE TRIGGER announce AFTER INSERT ON audit.entries FOR EACH ROW WHEN ((new.org_id IS NOT NULL)) EXECUTE FUNCTION audit.announce();


--
-- Name: entries check_outcome; Type: TRIGGER; Schema: audit; Owner: owner
--

CREATE TRIGGER check_outcome BEFORE INSERT ON audit.entries FOR EACH ROW WHEN ((new.follows IS NOT NULL)) EXECUTE FUNCTION audit.check_outcome();


--
-- Name: keys key_gives; Type: TRIGGER; Schema: auth; Owner: owner
--

CREATE TRIGGER key_gives BEFORE INSERT ON auth.keys FOR EACH ROW WHEN (((new.kind = 'agent'::text) AND (CURRENT_USER <> 'owner'::name))) EXECUTE FUNCTION identity.check_row_gives('use');


--
-- Name: keys key_issued; Type: TRIGGER; Schema: auth; Owner: owner
--

CREATE TRIGGER key_issued BEFORE UPDATE ON auth.keys FOR EACH ROW WHEN (((old.library_key_id IS DISTINCT FROM new.library_key_id) AND ((old.library_key_id IS NOT NULL) OR (old.ordered_with IS DISTINCT FROM (identity.caller()).credential_id)))) EXECUTE FUNCTION auth.key_issued();


--
-- Name: agent_sponsors sponsor_gives; Type: TRIGGER; Schema: auth; Owner: owner
--

CREATE TRIGGER sponsor_gives BEFORE UPDATE ON auth.agent_sponsors FOR EACH ROW WHEN (((new.accepted_at IS NOT NULL) AND (CURRENT_USER <> 'owner'::name))) EXECUTE FUNCTION identity.check_row_gives('stand_for');


--
-- Name: scimUser deleted_in_directory; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER deleted_in_directory AFTER DELETE ON better_auth."scimUser" FOR EACH ROW EXECUTE FUNCTION auth.deleted_in_directory();


--
-- Name: invitation inviter_may_give; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER inviter_may_give BEFORE UPDATE ON better_auth.invitation FOR EACH ROW WHEN (((old.status = 'pending'::text) AND (new.status = 'accepted'::text))) EXECUTE FUNCTION auth.inviter_may_give();


--
-- Name: member member_back; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER member_back AFTER INSERT ON better_auth.member FOR EACH ROW EXECUTE FUNCTION auth.member_back();


--
-- Name: member member_left; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER member_left AFTER DELETE ON better_auth.member FOR EACH ROW EXECUTE FUNCTION auth.member_left();


--
-- Name: member member_limit; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER member_limit AFTER INSERT ON better_auth.member FOR EACH ROW EXECUTE FUNCTION auth.member_limit();


--
-- Name: organization org_recorded; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER org_recorded AFTER INSERT OR DELETE ON better_auth.organization FOR EACH ROW EXECUTE FUNCTION auth.org_recorded();


--
-- Name: member owner_made; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER owner_made AFTER INSERT OR UPDATE ON better_auth.member FOR EACH ROW WHEN (('owner'::text = ANY (string_to_array(new.role, ','::text)))) EXECUTE FUNCTION auth.owner_made();


--
-- Name: member owner_stays; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER owner_stays AFTER DELETE OR UPDATE ON better_auth.member FOR EACH ROW WHEN (('owner'::text = ANY (string_to_array(old.role, ','::text)))) EXECUTE FUNCTION auth.owner_stays();


--
-- Name: organizationRole role_deleted; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_deleted AFTER DELETE ON better_auth."organizationRole" FOR EACH ROW EXECUTE FUNCTION auth.role_deleted();


--
-- Name: invitation role_exists; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_exists AFTER INSERT OR UPDATE ON better_auth.invitation FOR EACH ROW WHEN (((new.status = 'pending'::text) AND (new."expiresAt" > now()))) EXECUTE FUNCTION auth.role_exists();


--
-- Name: member role_exists; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_exists AFTER INSERT OR UPDATE ON better_auth.member FOR EACH ROW EXECUTE FUNCTION auth.role_exists();


--
-- Name: member role_fits; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_fits AFTER INSERT OR UPDATE ON better_auth.member FOR EACH ROW EXECUTE FUNCTION auth.role_fits();


--
-- Name: organizationRole role_limit; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_limit AFTER INSERT ON better_auth."organizationRole" FOR EACH ROW EXECUTE FUNCTION auth.org_limit('own_roles_per_org');


--
-- Name: organizationRole role_named; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_named AFTER INSERT OR UPDATE ON better_auth."organizationRole" FOR EACH ROW EXECUTE FUNCTION auth.role_named();


--
-- Name: organizationRole role_reads; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_reads AFTER INSERT OR UPDATE ON better_auth."organizationRole" FOR EACH ROW EXECUTE FUNCTION auth.role_reads();


--
-- Name: organizationRole role_renamed; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER role_renamed AFTER UPDATE ON better_auth."organizationRole" FOR EACH ROW WHEN ((old.role <> new.role)) EXECUTE FUNCTION auth.role_renamed();


--
-- Name: invitation stays_put; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER stays_put BEFORE UPDATE ON better_auth.invitation FOR EACH ROW WHEN ((old."organizationId" <> new."organizationId")) EXECUTE FUNCTION auth.stays_put();


--
-- Name: member stays_put; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER stays_put BEFORE UPDATE ON better_auth.member FOR EACH ROW WHEN (((old."organizationId" <> new."organizationId") OR (old."userId" <> new."userId"))) EXECUTE FUNCTION auth.stays_put();


--
-- Name: organizationRole stays_put; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER stays_put BEFORE UPDATE ON better_auth."organizationRole" FOR EACH ROW WHEN ((old."organizationId" <> new."organizationId")) EXECUTE FUNCTION auth.stays_put();


--
-- Name: team stays_put; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER stays_put BEFORE UPDATE ON better_auth.team FOR EACH ROW WHEN ((old."organizationId" <> new."organizationId")) EXECUTE FUNCTION auth.stays_put();


--
-- Name: scimUser switched_on; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER switched_on AFTER INSERT OR UPDATE ON better_auth."scimUser" FOR EACH ROW EXECUTE FUNCTION auth.switched_on();


--
-- Name: invitation take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE INSERT OR DELETE OR UPDATE ON better_auth.invitation FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: member take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE INSERT OR DELETE OR UPDATE ON better_auth.member FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: organization take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE DELETE ON better_auth.organization FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: organizationRole take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE INSERT OR DELETE OR UPDATE ON better_auth."organizationRole" FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: scimUser take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE INSERT OR DELETE OR UPDATE ON better_auth."scimUser" FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: team take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE INSERT ON better_auth.team FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: user take_turns; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER take_turns BEFORE DELETE OR UPDATE OF email ON better_auth."user" FOR EACH STATEMENT EXECUTE FUNCTION auth.take_turns();


--
-- Name: team team_limit; Type: TRIGGER; Schema: better_auth; Owner: owner
--

CREATE TRIGGER team_limit AFTER INSERT ON better_auth.team FOR EACH ROW EXECUTE FUNCTION auth.org_limit('teams_per_org');


--
-- Name: sessions guard_session_update; Type: TRIGGER; Schema: work; Owner: owner
--

CREATE TRIGGER guard_session_update BEFORE UPDATE ON work.sessions FOR EACH ROW WHEN ((CURRENT_USER <> 'owner'::name)) EXECUTE FUNCTION work.guard_session_update();


--
-- Name: entries entries_first; Type: FK CONSTRAINT; Schema: audit; Owner: owner
--

ALTER TABLE ONLY audit.entries
    ADD CONSTRAINT entries_first FOREIGN KEY (follows) REFERENCES audit.entries(id) ON DELETE SET NULL;


--
-- Name: agent_places agent_places_agent; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_places
    ADD CONSTRAINT agent_places_agent FOREIGN KEY (agent_id) REFERENCES auth.agents(id);


--
-- Name: agent_privileges agent_privileges_place; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_privileges
    ADD CONSTRAINT agent_privileges_place FOREIGN KEY (org_id, agent_id) REFERENCES auth.agent_places(org_id, agent_id);


--
-- Name: agent_restrictions agent_restrictions_place; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_restrictions
    ADD CONSTRAINT agent_restrictions_place FOREIGN KEY (org_id, agent_id) REFERENCES auth.agent_places(org_id, agent_id);


--
-- Name: agent_sponsors agent_sponsors_place; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_sponsors
    ADD CONSTRAINT agent_sponsors_place FOREIGN KEY (org_id, agent_id) REFERENCES auth.agent_places(org_id, agent_id);


--
-- Name: agent_suspensions agent_suspensions_place; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agent_suspensions
    ADD CONSTRAINT agent_suspensions_place FOREIGN KEY (org_id, agent_id) REFERENCES auth.agent_places(org_id, agent_id);


--
-- Name: agents agents_parent; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.agents
    ADD CONSTRAINT agents_parent FOREIGN KEY (parent_id) REFERENCES auth.agents(id);


--
-- Name: tool_grants tool_grants_place; Type: FK CONSTRAINT; Schema: auth; Owner: owner
--

ALTER TABLE ONLY auth.tool_grants
    ADD CONSTRAINT tool_grants_place FOREIGN KEY (org_id, agent_id) REFERENCES auth.agent_places(org_id, agent_id);


--
-- Name: account account_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.account
    ADD CONSTRAINT "account_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: invitation invitation_inviterId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.invitation
    ADD CONSTRAINT "invitation_inviterId_fkey" FOREIGN KEY ("inviterId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: invitation invitation_organizationId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.invitation
    ADD CONSTRAINT "invitation_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES better_auth.organization(id) ON DELETE CASCADE;


--
-- Name: member member_organizationId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.member
    ADD CONSTRAINT "member_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES better_auth.organization(id) ON DELETE CASCADE;


--
-- Name: member member_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.member
    ADD CONSTRAINT "member_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: oauthAccessToken oauthAccessToken_clientId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthAccessToken"
    ADD CONSTRAINT "oauthAccessToken_clientId_fkey" FOREIGN KEY ("clientId") REFERENCES better_auth."oauthClient"("clientId") ON DELETE CASCADE;


--
-- Name: oauthAccessToken oauthAccessToken_refreshId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthAccessToken"
    ADD CONSTRAINT "oauthAccessToken_refreshId_fkey" FOREIGN KEY ("refreshId") REFERENCES better_auth."oauthRefreshToken"(id) ON DELETE CASCADE;


--
-- Name: oauthAccessToken oauthAccessToken_sessionId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthAccessToken"
    ADD CONSTRAINT "oauthAccessToken_sessionId_fkey" FOREIGN KEY ("sessionId") REFERENCES better_auth.session(id) ON DELETE SET NULL;


--
-- Name: oauthAccessToken oauthAccessToken_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthAccessToken"
    ADD CONSTRAINT "oauthAccessToken_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: oauthClientResource oauthClientResource_clientId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClientResource"
    ADD CONSTRAINT "oauthClientResource_clientId_fkey" FOREIGN KEY ("clientId") REFERENCES better_auth."oauthClient"("clientId") ON DELETE CASCADE;


--
-- Name: oauthClientResource oauthClientResource_resourceId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClientResource"
    ADD CONSTRAINT "oauthClientResource_resourceId_fkey" FOREIGN KEY ("resourceId") REFERENCES better_auth."oauthResource"(identifier) ON DELETE CASCADE;


--
-- Name: oauthClient oauthClient_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthClient"
    ADD CONSTRAINT "oauthClient_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: oauthConsent oauthConsent_clientId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthConsent"
    ADD CONSTRAINT "oauthConsent_clientId_fkey" FOREIGN KEY ("clientId") REFERENCES better_auth."oauthClient"("clientId") ON DELETE CASCADE;


--
-- Name: oauthConsent oauthConsent_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthConsent"
    ADD CONSTRAINT "oauthConsent_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: oauthRefreshToken oauthRefreshToken_clientId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthRefreshToken"
    ADD CONSTRAINT "oauthRefreshToken_clientId_fkey" FOREIGN KEY ("clientId") REFERENCES better_auth."oauthClient"("clientId") ON DELETE CASCADE;


--
-- Name: oauthRefreshToken oauthRefreshToken_sessionId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthRefreshToken"
    ADD CONSTRAINT "oauthRefreshToken_sessionId_fkey" FOREIGN KEY ("sessionId") REFERENCES better_auth.session(id) ON DELETE SET NULL;


--
-- Name: oauthRefreshToken oauthRefreshToken_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."oauthRefreshToken"
    ADD CONSTRAINT "oauthRefreshToken_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: organizationRole organizationRole_organizationId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."organizationRole"
    ADD CONSTRAINT "organizationRole_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES better_auth.organization(id) ON DELETE CASCADE;


--
-- Name: passkey passkey_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.passkey
    ADD CONSTRAINT "passkey_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: scimGroupMember scimGroupMember_groupId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroupMember"
    ADD CONSTRAINT "scimGroupMember_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES better_auth."scimGroup"(id) ON DELETE CASCADE;


--
-- Name: scimGroupMember scimGroupMember_scimUserId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimGroupMember"
    ADD CONSTRAINT "scimGroupMember_scimUserId_fkey" FOREIGN KEY ("scimUserId") REFERENCES better_auth."scimUser"(id) ON DELETE CASCADE;


--
-- Name: scimIdentityTombstone scimIdentityTombstone_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimIdentityTombstone"
    ADD CONSTRAINT "scimIdentityTombstone_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: scimManagedConnectionEvent scimManagedConnectionEvent_connectionRecordId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedConnectionEvent"
    ADD CONSTRAINT "scimManagedConnectionEvent_connectionRecordId_fkey" FOREIGN KEY ("connectionRecordId") REFERENCES better_auth."scimManagedConnection"(id) ON DELETE CASCADE;


--
-- Name: scimManagedCredential scimManagedCredential_connectionRecordId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimManagedCredential"
    ADD CONSTRAINT "scimManagedCredential_connectionRecordId_fkey" FOREIGN KEY ("connectionRecordId") REFERENCES better_auth."scimManagedConnection"(id) ON DELETE CASCADE;


--
-- Name: scimProjectionGrant scimProjectionGrant_scimUserId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimProjectionGrant"
    ADD CONSTRAINT "scimProjectionGrant_scimUserId_fkey" FOREIGN KEY ("scimUserId") REFERENCES better_auth."scimUser"(id) ON DELETE CASCADE;


--
-- Name: scimProjectionGrant scimProjectionGrant_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimProjectionGrant"
    ADD CONSTRAINT "scimProjectionGrant_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: scimSubject scimSubject_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimSubject"
    ADD CONSTRAINT "scimSubject_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: scimUser scimUser_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."scimUser"
    ADD CONSTRAINT "scimUser_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: session session_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.session
    ADD CONSTRAINT "session_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: ssoProvider ssoProvider_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."ssoProvider"
    ADD CONSTRAINT "ssoProvider_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: teamMember teamMember_teamId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."teamMember"
    ADD CONSTRAINT "teamMember_teamId_fkey" FOREIGN KEY ("teamId") REFERENCES better_auth.team(id) ON DELETE CASCADE;


--
-- Name: teamMember teamMember_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."teamMember"
    ADD CONSTRAINT "teamMember_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: team team_organizationId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth.team
    ADD CONSTRAINT "team_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES better_auth.organization(id) ON DELETE CASCADE;


--
-- Name: twoFactor twoFactor_userId_fkey; Type: FK CONSTRAINT; Schema: better_auth; Owner: owner
--

ALTER TABLE ONLY better_auth."twoFactor"
    ADD CONSTRAINT "twoFactor_userId_fkey" FOREIGN KEY ("userId") REFERENCES better_auth."user"(id) ON DELETE CASCADE;


--
-- Name: _private_job_retirements _private_job_retirements_id_fkey; Type: FK CONSTRAINT; Schema: graphile_worker; Owner: owner
--

ALTER TABLE ONLY graphile_worker._private_job_retirements
    ADD CONSTRAINT _private_job_retirements_id_fkey FOREIGN KEY (id) REFERENCES graphile_worker._private_jobs(id) ON DELETE CASCADE;


--
-- Name: subjects first_use; Type: POLICY; Schema: analytics; Owner: owner
--

CREATE POLICY first_use ON analytics.subjects FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ((person_id IS NULL) OR (person_id = ( SELECT caller.person_behind
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))))));


--
-- Name: subjects own_org; Type: POLICY; Schema: analytics; Owner: owner
--

CREATE POLICY own_org ON analytics.subjects FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: subjects; Type: ROW SECURITY; Schema: analytics; Owner: owner
--

ALTER TABLE analytics.subjects ENABLE ROW LEVEL SECURITY;

--
-- Name: entries; Type: ROW SECURITY; Schema: audit; Owner: owner
--

ALTER TABLE audit.entries ENABLE ROW LEVEL SECURITY;

--
-- Name: entries own; Type: POLICY; Schema: audit; Owner: owner
--

CREATE POLICY own ON audit.entries FOR SELECT TO app USING ((((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('content.read'::text) AS may)) OR (person_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)))));


--
-- Name: agent_sponsors accepted; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY accepted ON auth.agent_sponsors FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)
  WHERE (caller.org_closed IS NOT TRUE))) AND (person_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)))));


--
-- Name: account_closings; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.account_closings ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_connections; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agent_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_places; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agent_places ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_privileges; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agent_privileges ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_restrictions; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agent_restrictions ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_sponsors; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agent_sponsors ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_suspensions; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agent_suspensions ENABLE ROW LEVEL SECURITY;

--
-- Name: agents; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.agents ENABLE ROW LEVEL SECURITY;

--
-- Name: app_limits; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.app_limits ENABLE ROW LEVEL SECURITY;

--
-- Name: app_roles; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.app_roles ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_sponsors asked; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY asked ON auth.agent_sponsors FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_manage(agent_id)));


--
-- Name: org_closings closed; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY closed ON auth.org_closings FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('orgs.delete'::text) AS may)));


--
-- Name: exports; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.exports ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_privileges given; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY given ON auth.agent_privileges FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (given_by = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_manage(agent_id) AND (identity.giving_refused_because(ARRAY[privilege]) IS NULL)));


--
-- Name: tool_grants given; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY given ON auth.tool_grants FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (granted_by = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_manage_holder(agent_id) AND identity.may_give_tool(tool)));


--
-- Name: agent_restrictions given_back; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY given_back ON auth.agent_restrictions FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_act_as(set_as, agent_id) AND ((privilege IS NULL) OR (identity.giving_refused_because(ARRAY[privilege]) IS NULL)) AND ((tool IS NULL) OR identity.may_give_tool(tool))));


--
-- Name: agent_connections in_force; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY in_force ON auth.agent_connections FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (withdrawn_at IS NULL) AND ((id = ( SELECT caller.credential_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) OR (person_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) OR identity.may_stop(agent_id)))) WITH CHECK ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: keys in_force; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY in_force ON auth.keys FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (withdrawn_at IS NULL) AND ((ordered_with = ( SELECT caller.credential_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) OR (id = ( SELECT caller.credential_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) OR (person_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) OR
CASE kind
    WHEN 'controller'::text THEN ( SELECT identity.may('controllers.manage'::text) AS may)
    WHEN 'session'::text THEN ((session_id = ( SELECT caller.session_id
       FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) OR ( SELECT identity.may('content.write'::text) AS may) OR identity.may_stop(agent_id))
    ELSE identity.may_stop(agent_id)
END) AND ((kind <> 'session'::text) OR (( SELECT caller.session_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) IS NULL) OR (session_id = ( SELECT caller.session_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)))))) WITH CHECK ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: keys; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.keys ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_places managed; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY managed ON auth.agent_places FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_manage(agent_id) AND ((removed_as IS NULL) OR identity.may_act_as(removed_as, agent_id))));


--
-- Name: keys ordered; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY ordered ON auth.keys FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (ordered_with = ( SELECT caller.credential_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND
CASE kind
    WHEN 'agent'::text THEN (identity.may_manage(agent_id) AND (person_id = ( SELECT caller.person_behind
       FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))))
    WHEN 'controller'::text THEN ( SELECT identity.may('controllers.manage'::text) AS may)
    ELSE false
END));


--
-- Name: keys ordered_for_session; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY ordered_for_session ON auth.keys FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (ordered_with = ( SELECT caller.credential_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (EXISTS ( SELECT
   FROM work.sessions session
  WHERE ((session.id = keys.session_id) AND (session.status <> 'ended'::text) AND (session.connection_id = ( SELECT caller.caller_id
           FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (session.agent_id = keys.agent_id) AND (session.created_by = keys.person_id) AND (session.signed_in_at = keys.signed_in_at) AND (session.deadline_at = keys.expires_at))))));


--
-- Name: org_closings; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.org_closings ENABLE ROW LEVEL SECURITY;

--
-- Name: org_stops; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.org_stops ENABLE ROW LEVEL SECURITY;

--
-- Name: exports own; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own ON auth.exports TO app USING (((requested_by = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND
CASE
    WHEN (org_id IS NULL) THEN (person_id = requested_by)
    ELSE ((org_id = ( SELECT caller.org_id
       FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('orgs.export'::text) AS may))
END));


--
-- Name: agent_connections own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.agent_connections FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: agent_places own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.agent_places FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: agent_privileges own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.agent_privileges FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: agent_restrictions own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.agent_restrictions FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: agent_sponsors own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.agent_sponsors FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: agent_suspensions own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.agent_suspensions FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: keys own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.keys FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: org_closings own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.org_closings FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: org_stops own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.org_stops FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: tool_grants own_org; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY own_org ON auth.tool_grants FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: products; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.products ENABLE ROW LEVEL SECURITY;

--
-- Name: removals; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.removals ENABLE ROW LEVEL SECURITY;

--
-- Name: org_closings reopened; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY reopened ON auth.org_closings FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('orgs.delete'::text) AS may)));


--
-- Name: agent_suspensions resumed; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY resumed ON auth.agent_suspensions FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_act_as(set_as, agent_id)));


--
-- Name: sensitive_privileges; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.sensitive_privileges ENABLE ROW LEVEL SECURITY;

--
-- Name: agent_sponsors stepped_back; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY stepped_back ON auth.agent_sponsors FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)
  WHERE (caller.org_closed IS NOT TRUE))) AND (person_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)))));


--
-- Name: agent_suspensions suspended; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY suspended ON auth.agent_suspensions FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (set_by = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_act_as(set_as, agent_id)));


--
-- Name: agent_privileges taken; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY taken ON auth.agent_privileges FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_manage(agent_id)));


--
-- Name: agent_restrictions taken; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY taken ON auth.agent_restrictions FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (set_by = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_act_as(set_as, agent_id)));


--
-- Name: tool_grants taken; Type: POLICY; Schema: auth; Owner: owner
--

CREATE POLICY taken ON auth.tool_grants FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND identity.may_manage_holder(agent_id)));


--
-- Name: tool_grants; Type: ROW SECURITY; Schema: auth; Owner: owner
--

ALTER TABLE auth.tool_grants ENABLE ROW LEVEL SECURITY;

--
-- Name: plan_limits; Type: ROW SECURITY; Schema: billing; Owner: owner
--

ALTER TABLE billing.plan_limits ENABLE ROW LEVEL SECURITY;

--
-- Name: announcements; Type: ROW SECURITY; Schema: core; Owner: owner
--

ALTER TABLE core.announcements ENABLE ROW LEVEL SECURITY;

--
-- Name: app_settings; Type: ROW SECURITY; Schema: core; Owner: owner
--

ALTER TABLE core.app_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: call_counts; Type: ROW SECURITY; Schema: core; Owner: owner
--

ALTER TABLE core.call_counts ENABLE ROW LEVEL SECURITY;

--
-- Name: announcements everybody; Type: POLICY; Schema: core; Owner: owner
--

CREATE POLICY everybody ON core.announcements FOR SELECT TO app USING (true);


--
-- Name: kept_answers; Type: ROW SECURITY; Schema: core; Owner: owner
--

ALTER TABLE core.kept_answers ENABLE ROW LEVEL SECURITY;

--
-- Name: kept_answers own; Type: POLICY; Schema: core; Owner: owner
--

CREATE POLICY own ON core.kept_answers TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (caller_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)))));


--
-- Name: data_keys; Type: ROW SECURITY; Schema: encryption; Owner: owner
--

ALTER TABLE encryption.data_keys ENABLE ROW LEVEL SECURITY;

--
-- Name: data_keys first_key; Type: POLICY; Schema: encryption; Owner: owner
--

CREATE POLICY first_key ON encryption.data_keys FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (version = 1)));


--
-- Name: data_keys own_org; Type: POLICY; Schema: encryption; Owner: owner
--

CREATE POLICY own_org ON encryption.data_keys FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: files colleagues; Type: POLICY; Schema: files; Owner: owner
--

CREATE POLICY colleagues ON files.files FOR SELECT TO app USING ((person_id IN ( SELECT members.user_id
   FROM identity.members)));


--
-- Name: files; Type: ROW SECURITY; Schema: files; Owner: owner
--

ALTER TABLE files.files ENABLE ROW LEVEL SECURITY;

--
-- Name: files own_org; Type: POLICY; Schema: files; Owner: owner
--

CREATE POLICY own_org ON files.files FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: files own_person; Type: POLICY; Schema: files; Owner: owner
--

CREATE POLICY own_person ON files.files TO app USING ((person_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: files remove_logo; Type: POLICY; Schema: files; Owner: owner
--

CREATE POLICY remove_logo ON files.files FOR DELETE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('orgs.update'::text) AS may)));


--
-- Name: files replace_logo; Type: POLICY; Schema: files; Owner: owner
--

CREATE POLICY replace_logo ON files.files FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('orgs.update'::text) AS may)));


--
-- Name: files set_logo; Type: POLICY; Schema: files; Owner: owner
--

CREATE POLICY set_logo ON files.files FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('orgs.update'::text) AS may)));


--
-- Name: _private_job_queues; Type: ROW SECURITY; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_job_queues ENABLE ROW LEVEL SECURITY;

--
-- Name: _private_jobs; Type: ROW SECURITY; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_jobs ENABLE ROW LEVEL SECURITY;

--
-- Name: _private_known_crontabs; Type: ROW SECURITY; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_known_crontabs ENABLE ROW LEVEL SECURITY;

--
-- Name: _private_tasks; Type: ROW SECURITY; Schema: graphile_worker; Owner: owner
--

ALTER TABLE graphile_worker._private_tasks ENABLE ROW LEVEL SECURITY;

--
-- Name: accounts; Type: ROW SECURITY; Schema: integrations; Owner: owner
--

ALTER TABLE integrations.accounts ENABLE ROW LEVEL SECURITY;

--
-- Name: github_links; Type: ROW SECURITY; Schema: integrations; Owner: owner
--

ALTER TABLE integrations.github_links ENABLE ROW LEVEL SECURITY;

--
-- Name: accounts own_org; Type: POLICY; Schema: integrations; Owner: owner
--

CREATE POLICY own_org ON integrations.accounts FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: github_links own_org; Type: POLICY; Schema: integrations; Owner: owner
--

CREATE POLICY own_org ON integrations.github_links FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: controller_contacts; Type: ROW SECURITY; Schema: work; Owner: owner
--

ALTER TABLE work.controller_contacts ENABLE ROW LEVEL SECURITY;

--
-- Name: controller_contacts first_heard; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY first_heard ON work.controller_contacts FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (connection_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (( SELECT caller.principal
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) = 'connection'::text)));


--
-- Name: controller_contacts heard_again; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY heard_again ON work.controller_contacts FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (connection_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (( SELECT caller.principal
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) = 'connection'::text)));


--
-- Name: controller_contacts own_org; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY own_org ON work.controller_contacts FOR SELECT TO app USING ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: sessions readers; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY readers ON work.sessions FOR SELECT TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (( SELECT identity.may('content.read'::text) AS may) OR ((connection_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (( SELECT caller.principal
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) = 'connection'::text)))));


--
-- Name: sessions reported_or_stopped; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY reported_or_stopped ON work.sessions FOR UPDATE TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (status <> 'ended'::text) AND (((connection_id = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (( SELECT caller.principal
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) = 'connection'::text)) OR work.may_stop(id, agent_id)))) WITH CHECK ((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))));


--
-- Name: sessions; Type: ROW SECURITY; Schema: work; Owner: owner
--

ALTER TABLE work.sessions ENABLE ROW LEVEL SECURITY;

--
-- Name: sessions starters; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY starters ON work.sessions FOR INSERT TO app WITH CHECK (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (( SELECT caller.principal
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because)) = 'person'::text) AND (created_by = ( SELECT caller.caller_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND (signed_in_at = ( SELECT caller.signed_in_at
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ( SELECT identity.may('content.write'::text) AS may) AND (EXISTS ( SELECT
   FROM auth.agent_places place
  WHERE ((place.org_id = sessions.org_id) AND (place.agent_id = sessions.agent_id) AND (place.removed_as IS NULL)))) AND (EXISTS ( SELECT
   FROM auth.keys key
  WHERE ((key.id = sessions.connection_id) AND (key.org_id = sessions.org_id) AND (key.kind = 'controller'::text) AND (key.withdrawn_at IS NULL)))) AND (status = 'dispatched'::text) AND (num_nonnulls(exit_reason, session_ref, started_at, ended_at, stop_requested_at) = 0)));


--
-- Name: sessions stoppable; Type: POLICY; Schema: work; Owner: owner
--

CREATE POLICY stoppable ON work.sessions FOR SELECT TO app USING (((org_id = ( SELECT caller.org_id
   FROM identity.caller() caller(caller_id, principal, org_id, org_closed, on_behalf_of, parent_agents, credential, credential_id, client, session_id, person_behind, signed_in_at, privileges, refused_because))) AND ((status <> 'ended'::text) OR ((exit_reason = 'stopped_by_person'::text) AND (stop_requested_at IS NOT NULL))) AND work.may_stop(id, agent_id)));


--
-- Name: SCHEMA analytics; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA analytics TO backup;
GRANT USAGE ON SCHEMA analytics TO app;


--
-- Name: SCHEMA audit; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA audit TO backup;
GRANT USAGE ON SCHEMA audit TO app;
GRANT USAGE ON SCHEMA audit TO auth;


--
-- Name: SCHEMA auth; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA auth TO backup;
GRANT USAGE ON SCHEMA auth TO app;


--
-- Name: SCHEMA better_auth; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA better_auth TO backup;
GRANT USAGE ON SCHEMA better_auth TO auth;


--
-- Name: SCHEMA billing; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA billing TO backup;


--
-- Name: SCHEMA core; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA core TO backup;
GRANT USAGE ON SCHEMA core TO app;
GRANT USAGE ON SCHEMA core TO auth;


--
-- Name: SCHEMA encryption; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA encryption TO backup;
GRANT USAGE ON SCHEMA encryption TO app;


--
-- Name: SCHEMA files; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA files TO backup;
GRANT USAGE ON SCHEMA files TO app;


--
-- Name: SCHEMA graphile_worker; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA graphile_worker TO backup;
GRANT USAGE ON SCHEMA graphile_worker TO app;


--
-- Name: SCHEMA identity; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA identity TO backup;
GRANT USAGE ON SCHEMA identity TO app;
GRANT USAGE ON SCHEMA identity TO auth;


--
-- Name: SCHEMA integrations; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA integrations TO backup;
GRANT USAGE ON SCHEMA integrations TO app;


--
-- Name: SCHEMA realtime; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA realtime TO backup;


--
-- Name: SCHEMA work; Type: ACL; Schema: -; Owner: owner
--

GRANT USAGE ON SCHEMA work TO backup;
GRANT USAGE ON SCHEMA work TO app;


--
-- Name: FUNCTION announce(); Type: ACL; Schema: audit; Owner: owner
--

REVOKE ALL ON FUNCTION audit.announce() FROM PUBLIC;


--
-- Name: FUNCTION check_outcome(); Type: ACL; Schema: audit; Owner: owner
--

REVOKE ALL ON FUNCTION audit.check_outcome() FROM PUBLIC;


--
-- Name: FUNCTION record(operation text, status bigint, objects jsonb, follows uuid); Type: ACL; Schema: audit; Owner: owner
--

REVOKE ALL ON FUNCTION audit.record(operation text, status bigint, objects jsonb, follows uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION audit.record(operation text, status bigint, objects jsonb, follows uuid) TO app;
GRANT ALL ON FUNCTION audit.record(operation text, status bigint, objects jsonb, follows uuid) TO auth;


--
-- Name: FUNCTION record_system(client text, org uuid, operation text, status bigint, objects jsonb, follows uuid); Type: ACL; Schema: audit; Owner: owner
--

REVOKE ALL ON FUNCTION audit.record_system(client text, org uuid, operation text, status bigint, objects jsonb, follows uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION audit.record_system(client text, org uuid, operation text, status bigint, objects jsonb, follows uuid) TO app;
GRANT ALL ON FUNCTION audit.record_system(client text, org uuid, operation text, status bigint, objects jsonb, follows uuid) TO auth;


--
-- Name: FUNCTION deleted_in_directory(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.deleted_in_directory() FROM PUBLIC;


--
-- Name: FUNCTION inviter_may_give(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.inviter_may_give() FROM PUBLIC;


--
-- Name: FUNCTION key_issued(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.key_issued() FROM PUBLIC;


--
-- Name: FUNCTION lift_stop(org uuid, lifted_by uuid); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.lift_stop(org uuid, lifted_by uuid) FROM PUBLIC;


--
-- Name: FUNCTION lock_memberships(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.lock_memberships() FROM PUBLIC;


--
-- Name: FUNCTION lock_org(org uuid); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.lock_org(org uuid) FROM PUBLIC;


--
-- Name: FUNCTION member_back(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.member_back() FROM PUBLIC;


--
-- Name: FUNCTION member_left(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.member_left() FROM PUBLIC;


--
-- Name: FUNCTION member_limit(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.member_limit() FROM PUBLIC;


--
-- Name: FUNCTION org_limit(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.org_limit() FROM PUBLIC;


--
-- Name: FUNCTION org_recorded(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.org_recorded() FROM PUBLIC;


--
-- Name: FUNCTION owner_made(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.owner_made() FROM PUBLIC;


--
-- Name: FUNCTION owner_stays(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.owner_stays() FROM PUBLIC;


--
-- Name: TABLE removals; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.removals TO backup;


--
-- Name: FUNCTION removals_of(org uuid, person uuid); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.removals_of(org uuid, person uuid) FROM PUBLIC;


--
-- Name: FUNCTION resume_agents(org uuid, agent uuid); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.resume_agents(org uuid, agent uuid) FROM PUBLIC;


--
-- Name: FUNCTION role_deleted(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.role_deleted() FROM PUBLIC;


--
-- Name: FUNCTION role_exists(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.role_exists() FROM PUBLIC;


--
-- Name: FUNCTION role_fits(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.role_fits() FROM PUBLIC;


--
-- Name: FUNCTION role_named(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.role_named() FROM PUBLIC;


--
-- Name: FUNCTION role_reads(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.role_reads() FROM PUBLIC;


--
-- Name: FUNCTION role_renamed(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.role_renamed() FROM PUBLIC;


--
-- Name: FUNCTION stays_put(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.stays_put() FROM PUBLIC;


--
-- Name: FUNCTION stop_org(org uuid, reason text, stopped_by uuid); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.stop_org(org uuid, reason text, stopped_by uuid) FROM PUBLIC;


--
-- Name: FUNCTION switched_on(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.switched_on() FROM PUBLIC;


--
-- Name: FUNCTION take_turns(); Type: ACL; Schema: auth; Owner: owner
--

REVOKE ALL ON FUNCTION auth.take_turns() FROM PUBLIC;


--
-- Name: FUNCTION member_limit(org uuid); Type: ACL; Schema: billing; Owner: owner
--

REVOKE ALL ON FUNCTION billing.member_limit(org uuid) FROM PUBLIC;


--
-- Name: FUNCTION app_mode(); Type: ACL; Schema: core; Owner: owner
--

REVOKE ALL ON FUNCTION core.app_mode() FROM PUBLIC;
GRANT ALL ON FUNCTION core.app_mode() TO app;
GRANT ALL ON FUNCTION core.app_mode() TO auth;


--
-- Name: FUNCTION changed_since(claim uuid, in_same_session boolean); Type: ACL; Schema: core; Owner: owner
--

REVOKE ALL ON FUNCTION core.changed_since(claim uuid, in_same_session boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION core.changed_since(claim uuid, in_same_session boolean) TO app;


--
-- Name: FUNCTION count_call(keys text[], most integer[]); Type: ACL; Schema: core; Owner: owner
--

REVOKE ALL ON FUNCTION core.count_call(keys text[], most integer[]) FROM PUBLIC;
GRANT ALL ON FUNCTION core.count_call(keys text[], most integer[]) TO app;


--
-- Name: TABLE _private_jobs; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker._private_jobs TO backup;


--
-- Name: FUNCTION admit(kind text, credential text, org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.admit(kind text, credential text, org uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.admit(kind text, credential text, org uuid) TO app;
GRANT ALL ON FUNCTION identity.admit(kind text, credential text, org uuid) TO auth;


--
-- Name: FUNCTION admit_again(caller_id uuid, credential_id uuid, org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.admit_again(caller_id uuid, credential_id uuid, org uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.admit_again(caller_id uuid, credential_id uuid, org uuid) TO app;


--
-- Name: FUNCTION agent_rights(org uuid, agents uuid[]); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.agent_rights(org uuid, agents uuid[]) FROM PUBLIC;


--
-- Name: FUNCTION block_product(client text, blocked boolean); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.block_product(client text, blocked boolean) FROM PUBLIC;


--
-- Name: FUNCTION caller(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.caller() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.caller() TO app;


--
-- Name: FUNCTION check_giving(act text, target uuid, roles text[], privileges text[]); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.check_giving(act text, target uuid, roles text[], privileges text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.check_giving(act text, target uuid, roles text[], privileges text[]) TO app;
GRANT ALL ON FUNCTION identity.check_giving(act text, target uuid, roles text[], privileges text[]) TO auth;


--
-- Name: FUNCTION check_resuming(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.check_resuming() FROM PUBLIC;


--
-- Name: FUNCTION check_row_gives(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.check_row_gives() FROM PUBLIC;


--
-- Name: FUNCTION close_account(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.close_account() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.close_account() TO auth;


--
-- Name: FUNCTION connect_agent(agent uuid, client text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.connect_agent(agent uuid, client text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.connect_agent(agent uuid, client text) TO auth;


--
-- Name: FUNCTION export_rows(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.export_rows() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.export_rows() TO app;


--
-- Name: FUNCTION find_members(words text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.find_members(words text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.find_members(words text) TO app;


--
-- Name: FUNCTION giving_refused_because(privileges text[]); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.giving_refused_because(privileges text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.giving_refused_because(privileges text[]) TO app;


--
-- Name: FUNCTION has_tool(org uuid, agent uuid, tool text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.has_tool(org uuid, agent uuid, tool text) FROM PUBLIC;


--
-- Name: FUNCTION is_sensitive(privileges text[]); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.is_sensitive(privileges text[]) FROM PUBLIC;


--
-- Name: FUNCTION let_in(caller identity.caller); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.let_in(caller identity.caller) FROM PUBLIC;


--
-- Name: FUNCTION lift_stop(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.lift_stop() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.lift_stop() TO app;


--
-- Name: FUNCTION line_of(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.line_of(agent uuid) FROM PUBLIC;


--
-- Name: FUNCTION list_agents(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.list_agents() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.list_agents() TO app;


--
-- Name: FUNCTION lock_org(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.lock_org() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.lock_org() TO app;


--
-- Name: FUNCTION look_at_credential(credential_id uuid, org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.look_at_credential(credential_id uuid, org uuid) FROM PUBLIC;


--
-- Name: FUNCTION look_at_person(person uuid, org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.look_at_person(person uuid, org uuid) FROM PUBLIC;


--
-- Name: FUNCTION may(privilege text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may(privilege text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may(privilege text) TO app;
GRANT ALL ON FUNCTION identity.may(privilege text) TO auth;


--
-- Name: FUNCTION may_act_as(set_as text, agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may_act_as(set_as text, agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may_act_as(set_as text, agent uuid) TO app;


--
-- Name: FUNCTION may_give_tool(tool text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may_give_tool(tool text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may_give_tool(tool text) TO app;


--
-- Name: FUNCTION may_manage(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may_manage(agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may_manage(agent uuid) TO app;


--
-- Name: FUNCTION may_manage_holder(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may_manage_holder(agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may_manage_holder(agent uuid) TO app;


--
-- Name: FUNCTION may_stop(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may_stop(agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may_stop(agent uuid) TO app;


--
-- Name: FUNCTION may_use_tool(tool text, privilege text, needs_grant boolean); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.may_use_tool(tool text, privilege text, needs_grant boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.may_use_tool(tool text, privilege text, needs_grant boolean) TO app;


--
-- Name: FUNCTION operator_lift(org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.operator_lift(org uuid) FROM PUBLIC;


--
-- Name: FUNCTION operator_resume(org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.operator_resume(org uuid) FROM PUBLIC;


--
-- Name: FUNCTION operator_stop(org uuid, reason text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.operator_stop(org uuid, reason text) FROM PUBLIC;


--
-- Name: FUNCTION place_agent(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.place_agent(agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.place_agent(agent uuid) TO app;


--
-- Name: FUNCTION plan_of(org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.plan_of(org uuid) FROM PUBLIC;


--
-- Name: FUNCTION privileges_of(roles text[], org uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.privileges_of(roles text[], org uuid) FROM PUBLIC;


--
-- Name: FUNCTION refuse(reason text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.refuse(reason text) FROM PUBLIC;


--
-- Name: FUNCTION resume_agents(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.resume_agents(agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.resume_agents(agent uuid) TO app;


--
-- Name: FUNCTION rights_of(org uuid, account uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.rights_of(org uuid, account uuid) FROM PUBLIC;


--
-- Name: FUNCTION set_child_rules(agent uuid, may_create_children boolean, children_ceiling jsonb, depth_limit bigint); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.set_child_rules(agent uuid, may_create_children boolean, children_ceiling jsonb, depth_limit bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.set_child_rules(agent uuid, may_create_children boolean, children_ceiling jsonb, depth_limit bigint) TO app;


--
-- Name: FUNCTION signed_in_recently(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.signed_in_recently() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.signed_in_recently() TO app;


--
-- Name: FUNCTION stands(credential_id uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.stands(credential_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.stands(credential_id uuid) TO app;
GRANT ALL ON FUNCTION identity.stands(credential_id uuid) TO auth;


--
-- Name: FUNCTION stop_agents(reason text); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.stop_agents(reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.stop_agents(reason text) TO app;


--
-- Name: FUNCTION take_over(agent uuid); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.take_over(agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.take_over(agent uuid) TO app;


--
-- Name: FUNCTION version(); Type: ACL; Schema: identity; Owner: owner
--

REVOKE ALL ON FUNCTION identity.version() FROM PUBLIC;
GRANT ALL ON FUNCTION identity.version() TO app;


--
-- Name: FUNCTION lo_creat(integer); Type: ACL; Schema: pg_catalog; Owner: postgres
--

REVOKE ALL ON FUNCTION pg_catalog.lo_creat(integer) FROM PUBLIC;


--
-- Name: FUNCTION lo_create(oid); Type: ACL; Schema: pg_catalog; Owner: postgres
--

REVOKE ALL ON FUNCTION pg_catalog.lo_create(oid) FROM PUBLIC;


--
-- Name: FUNCTION lo_from_bytea(oid, bytea); Type: ACL; Schema: pg_catalog; Owner: postgres
--

REVOKE ALL ON FUNCTION pg_catalog.lo_from_bytea(oid, bytea) FROM PUBLIC;


--
-- Name: FUNCTION signal(org uuid, topic text); Type: ACL; Schema: realtime; Owner: owner
--

REVOKE ALL ON FUNCTION realtime.signal(org uuid, topic text) FROM PUBLIC;


--
-- Name: FUNCTION guard_session_update(); Type: ACL; Schema: work; Owner: owner
--

REVOKE ALL ON FUNCTION work.guard_session_update() FROM PUBLIC;


--
-- Name: FUNCTION may_stop(session uuid, agent uuid); Type: ACL; Schema: work; Owner: owner
--

REVOKE ALL ON FUNCTION work.may_stop(session uuid, agent uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION work.may_stop(session uuid, agent uuid) TO app;


--
-- Name: TABLE subjects; Type: ACL; Schema: analytics; Owner: owner
--

GRANT SELECT ON TABLE analytics.subjects TO backup;
GRANT SELECT,INSERT ON TABLE analytics.subjects TO app;


--
-- Name: TABLE entries; Type: ACL; Schema: audit; Owner: owner
--

GRANT SELECT ON TABLE audit.entries TO backup;
GRANT SELECT ON TABLE audit.entries TO app;


--
-- Name: TABLE account_closings; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.account_closings TO backup;


--
-- Name: TABLE agent_connections; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agent_connections TO backup;
GRANT SELECT ON TABLE auth.agent_connections TO app;


--
-- Name: COLUMN agent_connections.last_used_at; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(last_used_at) ON TABLE auth.agent_connections TO app;


--
-- Name: COLUMN agent_connections.withdrawn_at; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(withdrawn_at) ON TABLE auth.agent_connections TO app;


--
-- Name: TABLE agent_places; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agent_places TO backup;
GRANT SELECT ON TABLE auth.agent_places TO app;


--
-- Name: COLUMN agent_places.removed_as; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(removed_as) ON TABLE auth.agent_places TO app;


--
-- Name: TABLE agent_privileges; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agent_privileges TO backup;
GRANT SELECT,INSERT,DELETE ON TABLE auth.agent_privileges TO app;


--
-- Name: TABLE agent_restrictions; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agent_restrictions TO backup;
GRANT SELECT,INSERT,DELETE ON TABLE auth.agent_restrictions TO app;


--
-- Name: TABLE agent_sponsors; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agent_sponsors TO backup;
GRANT SELECT,DELETE ON TABLE auth.agent_sponsors TO app;


--
-- Name: COLUMN agent_sponsors.org_id; Type: ACL; Schema: auth; Owner: owner
--

GRANT INSERT(org_id) ON TABLE auth.agent_sponsors TO app;


--
-- Name: COLUMN agent_sponsors.agent_id; Type: ACL; Schema: auth; Owner: owner
--

GRANT INSERT(agent_id) ON TABLE auth.agent_sponsors TO app;


--
-- Name: COLUMN agent_sponsors.person_id; Type: ACL; Schema: auth; Owner: owner
--

GRANT INSERT(person_id) ON TABLE auth.agent_sponsors TO app;


--
-- Name: COLUMN agent_sponsors.accepted_at; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(accepted_at) ON TABLE auth.agent_sponsors TO app;


--
-- Name: TABLE agent_suspensions; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agent_suspensions TO backup;
GRANT SELECT,INSERT,DELETE ON TABLE auth.agent_suspensions TO app;


--
-- Name: TABLE agents; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.agents TO backup;


--
-- Name: TABLE app_limits; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.app_limits TO backup;


--
-- Name: TABLE app_roles; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.app_roles TO backup;


--
-- Name: TABLE exports; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.exports TO backup;
GRANT SELECT,INSERT ON TABLE auth.exports TO app;


--
-- Name: COLUMN exports.status; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(status) ON TABLE auth.exports TO app;


--
-- Name: COLUMN exports.expires_at; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(expires_at) ON TABLE auth.exports TO app;


--
-- Name: COLUMN exports.main_key_id; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(main_key_id) ON TABLE auth.exports TO app;


--
-- Name: COLUMN exports.key_wrapped; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(key_wrapped) ON TABLE auth.exports TO app;


--
-- Name: TABLE keys; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.keys TO backup;
GRANT SELECT,INSERT ON TABLE auth.keys TO app;


--
-- Name: COLUMN keys.library_key_id; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(library_key_id) ON TABLE auth.keys TO app;


--
-- Name: COLUMN keys.last_used_at; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(last_used_at) ON TABLE auth.keys TO app;


--
-- Name: COLUMN keys.withdrawn_at; Type: ACL; Schema: auth; Owner: owner
--

GRANT UPDATE(withdrawn_at) ON TABLE auth.keys TO app;


--
-- Name: TABLE org_closings; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.org_closings TO backup;
GRANT SELECT,DELETE ON TABLE auth.org_closings TO app;


--
-- Name: COLUMN org_closings.org_id; Type: ACL; Schema: auth; Owner: owner
--

GRANT INSERT(org_id) ON TABLE auth.org_closings TO app;


--
-- Name: TABLE org_stops; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.org_stops TO backup;
GRANT SELECT ON TABLE auth.org_stops TO app;


--
-- Name: TABLE products; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.products TO backup;


--
-- Name: TABLE sensitive_privileges; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.sensitive_privileges TO backup;


--
-- Name: TABLE tool_grants; Type: ACL; Schema: auth; Owner: owner
--

GRANT SELECT ON TABLE auth.tool_grants TO backup;
GRANT SELECT,INSERT,DELETE ON TABLE auth.tool_grants TO app;


--
-- Name: TABLE account; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.account TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.account TO auth;


--
-- Name: TABLE apikey; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.apikey TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.apikey TO auth;


--
-- Name: TABLE "deviceCode"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."deviceCode" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."deviceCode" TO auth;


--
-- Name: TABLE invitation; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.invitation TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.invitation TO auth;


--
-- Name: TABLE jwks; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.jwks TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.jwks TO auth;


--
-- Name: TABLE member; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.member TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.member TO auth;


--
-- Name: TABLE "oauthAccessToken"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthAccessToken" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthAccessToken" TO auth;


--
-- Name: TABLE "oauthClient"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthClient" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthClient" TO auth;


--
-- Name: TABLE "oauthClientAssertion"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthClientAssertion" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthClientAssertion" TO auth;


--
-- Name: TABLE "oauthClientResource"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthClientResource" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthClientResource" TO auth;


--
-- Name: TABLE "oauthConsent"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthConsent" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthConsent" TO auth;


--
-- Name: TABLE "oauthRefreshToken"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthRefreshToken" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthRefreshToken" TO auth;


--
-- Name: TABLE "oauthResource"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."oauthResource" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."oauthResource" TO auth;


--
-- Name: TABLE organization; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.organization TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.organization TO auth;


--
-- Name: TABLE "organizationRole"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."organizationRole" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."organizationRole" TO auth;


--
-- Name: TABLE passkey; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.passkey TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.passkey TO auth;


--
-- Name: TABLE "rateLimit"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."rateLimit" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."rateLimit" TO auth;


--
-- Name: TABLE "scimConnectionBinding"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimConnectionBinding" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimConnectionBinding" TO auth;


--
-- Name: TABLE "scimGroup"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimGroup" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimGroup" TO auth;


--
-- Name: TABLE "scimGroupMember"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimGroupMember" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimGroupMember" TO auth;


--
-- Name: TABLE "scimIdentityTombstone"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimIdentityTombstone" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimIdentityTombstone" TO auth;


--
-- Name: TABLE "scimManagedConnection"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimManagedConnection" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimManagedConnection" TO auth;


--
-- Name: TABLE "scimManagedConnectionEvent"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimManagedConnectionEvent" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimManagedConnectionEvent" TO auth;


--
-- Name: TABLE "scimManagedCredential"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimManagedCredential" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimManagedCredential" TO auth;


--
-- Name: TABLE "scimProjectionGrant"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimProjectionGrant" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimProjectionGrant" TO auth;


--
-- Name: TABLE "scimSubject"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimSubject" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimSubject" TO auth;


--
-- Name: TABLE "scimUser"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."scimUser" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."scimUser" TO auth;


--
-- Name: TABLE session; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.session TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.session TO auth;


--
-- Name: TABLE "ssoProvider"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."ssoProvider" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."ssoProvider" TO auth;


--
-- Name: TABLE subscription; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.subscription TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.subscription TO auth;


--
-- Name: TABLE team; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.team TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.team TO auth;


--
-- Name: TABLE "teamMember"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."teamMember" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."teamMember" TO auth;


--
-- Name: TABLE "twoFactor"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."twoFactor" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."twoFactor" TO auth;


--
-- Name: TABLE "user"; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth."user" TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth."user" TO auth;


--
-- Name: TABLE verification; Type: ACL; Schema: better_auth; Owner: owner
--

GRANT SELECT ON TABLE better_auth.verification TO backup;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE better_auth.verification TO auth;


--
-- Name: TABLE plan_limits; Type: ACL; Schema: billing; Owner: owner
--

GRANT SELECT ON TABLE billing.plan_limits TO backup;


--
-- Name: TABLE announcements; Type: ACL; Schema: core; Owner: owner
--

GRANT SELECT ON TABLE core.announcements TO backup;
GRANT SELECT ON TABLE core.announcements TO app;


--
-- Name: TABLE app_settings; Type: ACL; Schema: core; Owner: owner
--

GRANT SELECT ON TABLE core.app_settings TO backup;


--
-- Name: TABLE call_counts; Type: ACL; Schema: core; Owner: owner
--

GRANT SELECT ON TABLE core.call_counts TO backup;


--
-- Name: TABLE kept_answers; Type: ACL; Schema: core; Owner: owner
--

GRANT SELECT ON TABLE core.kept_answers TO backup;
GRANT SELECT,INSERT ON TABLE core.kept_answers TO app;


--
-- Name: COLUMN kept_answers.new_id; Type: ACL; Schema: core; Owner: owner
--

GRANT UPDATE(new_id) ON TABLE core.kept_answers TO app;


--
-- Name: COLUMN kept_answers.entry_id; Type: ACL; Schema: core; Owner: owner
--

GRANT UPDATE(entry_id) ON TABLE core.kept_answers TO app;


--
-- Name: COLUMN kept_answers.claimed_at; Type: ACL; Schema: core; Owner: owner
--

GRANT UPDATE(claimed_at) ON TABLE core.kept_answers TO app;


--
-- Name: COLUMN kept_answers.status; Type: ACL; Schema: core; Owner: owner
--

GRANT UPDATE(status) ON TABLE core.kept_answers TO app;


--
-- Name: COLUMN kept_answers.answer_sealed; Type: ACL; Schema: core; Owner: owner
--

GRANT UPDATE(answer_sealed) ON TABLE core.kept_answers TO app;


--
-- Name: TABLE data_keys; Type: ACL; Schema: encryption; Owner: owner
--

GRANT SELECT ON TABLE encryption.data_keys TO backup;
GRANT SELECT,INSERT ON TABLE encryption.data_keys TO app;


--
-- Name: TABLE files; Type: ACL; Schema: files; Owner: owner
--

GRANT SELECT ON TABLE files.files TO backup;
GRANT SELECT,INSERT,DELETE ON TABLE files.files TO app;


--
-- Name: COLUMN files.object_key; Type: ACL; Schema: files; Owner: owner
--

GRANT UPDATE(object_key) ON TABLE files.files TO app;


--
-- Name: COLUMN files.media_type; Type: ACL; Schema: files; Owner: owner
--

GRANT UPDATE(media_type) ON TABLE files.files TO app;


--
-- Name: COLUMN files.size; Type: ACL; Schema: files; Owner: owner
--

GRANT UPDATE(size) ON TABLE files.files TO app;


--
-- Name: COLUMN files.width; Type: ACL; Schema: files; Owner: owner
--

GRANT UPDATE(width) ON TABLE files.files TO app;


--
-- Name: COLUMN files.height; Type: ACL; Schema: files; Owner: owner
--

GRANT UPDATE(height) ON TABLE files.files TO app;


--
-- Name: COLUMN files.updated_at; Type: ACL; Schema: files; Owner: owner
--

GRANT UPDATE(updated_at) ON TABLE files.files TO app;


--
-- Name: TABLE _private_job_queues; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker._private_job_queues TO backup;


--
-- Name: TABLE _private_job_retirements; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker._private_job_retirements TO backup;


--
-- Name: TABLE _private_known_crontabs; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker._private_known_crontabs TO backup;


--
-- Name: TABLE _private_tasks; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker._private_tasks TO backup;


--
-- Name: TABLE _private_workers; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker._private_workers TO backup;


--
-- Name: SEQUENCE job_queues_id_seq; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON SEQUENCE graphile_worker.job_queues_id_seq TO backup;


--
-- Name: TABLE jobs; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker.jobs TO backup;


--
-- Name: SEQUENCE jobs_id_seq1; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON SEQUENCE graphile_worker.jobs_id_seq1 TO backup;


--
-- Name: TABLE migrations; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON TABLE graphile_worker.migrations TO backup;
GRANT SELECT ON TABLE graphile_worker.migrations TO app;


--
-- Name: SEQUENCE tasks_id_seq; Type: ACL; Schema: graphile_worker; Owner: owner
--

GRANT SELECT ON SEQUENCE graphile_worker.tasks_id_seq TO backup;


--
-- Name: TABLE agents; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.agents TO backup;
GRANT SELECT ON TABLE identity.agents TO app;


--
-- Name: TABLE all_accounts; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.all_accounts TO backup;


--
-- Name: TABLE all_credentials; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.all_credentials TO backup;


--
-- Name: TABLE all_roles; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.all_roles TO backup;


--
-- Name: TABLE all_members; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.all_members TO backup;


--
-- Name: TABLE all_subscriptions; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.all_subscriptions TO backup;


--
-- Name: TABLE company_sign_ins; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.company_sign_ins TO backup;
GRANT SELECT ON TABLE identity.company_sign_ins TO app;


--
-- Name: TABLE directories; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.directories TO backup;
GRANT SELECT ON TABLE identity.directories TO app;


--
-- Name: TABLE invitations; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.invitations TO backup;
GRANT SELECT ON TABLE identity.invitations TO app;


--
-- Name: TABLE keys; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.keys TO backup;
GRANT SELECT ON TABLE identity.keys TO app;


--
-- Name: TABLE members; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.members TO backup;
GRANT SELECT ON TABLE identity.members TO app;


--
-- Name: TABLE orgs; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.orgs TO backup;
GRANT SELECT ON TABLE identity.orgs TO app;


--
-- Name: TABLE roles; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.roles TO backup;
GRANT SELECT ON TABLE identity.roles TO app;


--
-- Name: TABLE subscriptions; Type: ACL; Schema: identity; Owner: owner
--

GRANT SELECT ON TABLE identity.subscriptions TO backup;
GRANT SELECT ON TABLE identity.subscriptions TO app;


--
-- Name: TABLE accounts; Type: ACL; Schema: integrations; Owner: owner
--

GRANT SELECT ON TABLE integrations.accounts TO backup;
GRANT SELECT ON TABLE integrations.accounts TO app;


--
-- Name: TABLE github_links; Type: ACL; Schema: integrations; Owner: owner
--

GRANT SELECT ON TABLE integrations.github_links TO backup;
GRANT SELECT ON TABLE integrations.github_links TO app;


--
-- Name: TABLE _sqlx_migrations; Type: ACL; Schema: public; Owner: owner
--

GRANT SELECT ON TABLE public._sqlx_migrations TO backup;
GRANT SELECT ON TABLE public._sqlx_migrations TO app;


--
-- Name: TABLE controller_contacts; Type: ACL; Schema: work; Owner: owner
--

GRANT SELECT ON TABLE work.controller_contacts TO backup;
GRANT SELECT,INSERT ON TABLE work.controller_contacts TO app;


--
-- Name: COLUMN controller_contacts.last_heard_at; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(last_heard_at) ON TABLE work.controller_contacts TO app;


--
-- Name: TABLE sessions; Type: ACL; Schema: work; Owner: owner
--

GRANT SELECT ON TABLE work.sessions TO backup;
GRANT SELECT,INSERT ON TABLE work.sessions TO app;


--
-- Name: COLUMN sessions.status; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(status) ON TABLE work.sessions TO app;


--
-- Name: COLUMN sessions.exit_reason; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(exit_reason) ON TABLE work.sessions TO app;


--
-- Name: COLUMN sessions.session_ref; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(session_ref) ON TABLE work.sessions TO app;


--
-- Name: COLUMN sessions.stop_requested_at; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(stop_requested_at) ON TABLE work.sessions TO app;


--
-- Name: COLUMN sessions.started_at; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(started_at) ON TABLE work.sessions TO app;


--
-- Name: COLUMN sessions.ended_at; Type: ACL; Schema: work; Owner: owner
--

GRANT UPDATE(ended_at) ON TABLE work.sessions TO app;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: -; Owner: owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE owner GRANT SELECT ON SEQUENCES TO backup;


--
-- Name: DEFAULT PRIVILEGES FOR SCHEMAS; Type: DEFAULT ACL; Schema: -; Owner: owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE owner GRANT USAGE ON SCHEMAS TO backup;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: -; Owner: owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE owner GRANT SELECT ON TABLES TO backup;


--
-- PostgreSQL database dump complete
--

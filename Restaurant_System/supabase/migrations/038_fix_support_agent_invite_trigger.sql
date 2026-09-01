-- ============================================================================
-- FIX: "Database error saving new user" when inviting a support agent
--
-- Cause: accept_support_agent_invite() is SECURITY DEFINER but had no fixed
-- search_path. Supabase Auth (GoTrue) inserts into auth.users as the
-- supabase_auth_admin role, whose search_path does not include `public`, so
-- support_agent_invites could not be resolved and Auth rolled back the user.
-- This is the same failure that migration 023 fixed for handle_new_user().
--
-- Also hardened: agent provisioning is now best-effort. If anything in the
-- promotion fails, the new auth user is still created and a warning is logged
-- instead of blocking sign-up entirely.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.accept_support_agent_invite()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_invite public.support_agent_invites%ROWTYPE;
    v_queue_key TEXT;
BEGIN
    IF NEW.email IS NULL OR trim(NEW.email) = '' THEN
        RETURN NEW;
    END IF;

    SELECT * INTO v_invite
    FROM public.support_agent_invites
    WHERE lower(email) = lower(NEW.email)
      AND status = 'pending'
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    -- The email column is UNIQUE, so an agent row left over from a previous
    -- auth user would abort the insert. Treat that as already provisioned.
    IF EXISTS (
        SELECT 1 FROM public.support_agents
        WHERE lower(email) = lower(NEW.email) AND id <> NEW.id
    ) THEN
        RAISE WARNING
            'support agent already exists for %, skipping invite promotion',
            NEW.email;
        RETURN NEW;
    END IF;

    INSERT INTO public.support_agents (
        id, email, display_name, role, team_id, max_concurrent_chats, status
    ) VALUES (
        NEW.id,
        NEW.email,
        v_invite.display_name,
        v_invite.role,
        v_invite.team_id,
        v_invite.max_concurrent_chats,
        'active'
    )
    ON CONFLICT (id) DO NOTHING;

    FOR v_queue_key IN
        SELECT jsonb_array_elements_text(v_invite.queue_keys)
    LOOP
        INSERT INTO public.support_agent_queues (agent_id, queue_id)
        SELECT NEW.id, q.id
        FROM public.support_queues q
        WHERE q.key = v_queue_key
        ON CONFLICT DO NOTHING;
    END LOOP;

    UPDATE public.support_agent_invites
    SET status = 'accepted', accepted_at = NOW()
    WHERE id = v_invite.id;

    RETURN NEW;
EXCEPTION
    WHEN OTHERS THEN
        -- Never let support provisioning break account creation.
        RAISE WARNING
            'accept_support_agent_invite failed for %: %', NEW.email, SQLERRM;
        RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_accept_support_agent_invite ON auth.users;
CREATE TRIGGER trg_accept_support_agent_invite
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.accept_support_agent_invite();

-- GoTrue runs the insert as supabase_auth_admin, so that role must be able to
-- execute the trigger function.
GRANT EXECUTE ON FUNCTION public.accept_support_agent_invite()
    TO supabase_auth_admin;

-- ----------------------------------------------------------------------------
-- Self-heal: promote invites for auth users that already exist.
--
-- Use this if an auth user was created before their invite row existed, or
-- while the trigger above was failing.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.promote_pending_support_invites()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_row RECORD;
    v_queue_key TEXT;
    v_count INTEGER := 0;
BEGIN
    IF NOT is_platform_admin() AND NOT is_support_manager() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    FOR v_row IN
        SELECT i.*, u.id AS user_id, u.email AS user_email
        FROM public.support_agent_invites i
        JOIN auth.users u ON lower(u.email) = lower(i.email)
        WHERE i.status = 'pending'
    LOOP
        INSERT INTO public.support_agents (
            id, email, display_name, role, team_id,
            max_concurrent_chats, status
        ) VALUES (
            v_row.user_id,
            v_row.user_email,
            v_row.display_name,
            v_row.role,
            v_row.team_id,
            v_row.max_concurrent_chats,
            'active'
        )
        ON CONFLICT (id) DO NOTHING;

        FOR v_queue_key IN
            SELECT jsonb_array_elements_text(v_row.queue_keys)
        LOOP
            INSERT INTO public.support_agent_queues (agent_id, queue_id)
            SELECT v_row.user_id, q.id
            FROM public.support_queues q
            WHERE q.key = v_queue_key
            ON CONFLICT DO NOTHING;
        END LOOP;

        UPDATE public.support_agent_invites
        SET status = 'accepted', accepted_at = NOW()
        WHERE id = v_row.id;

        v_count := v_count + 1;
    END LOOP;

    RETURN v_count;
END;
$$;

GRANT EXECUTE ON FUNCTION public.promote_pending_support_invites()
    TO authenticated;

-- ============================================================================
-- FIX: Customer signup "Database error saving new user"
-- Run this in Supabase SQL Editor (once).
--
-- Cause: handle_new_user() inserts into customers + wallets during auth signup,
-- but wallets had no INSERT policy and the function lacked a fixed search_path,
-- so the trigger failed and Auth rolled back the new user.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF COALESCE(NEW.raw_user_meta_data->>'user_type', '') = 'customer' THEN
        INSERT INTO public.customers (id, email, display_name, phone)
        VALUES (
            NEW.id,
            COALESCE(NEW.email, ''),
            COALESCE(
                NULLIF(TRIM(NEW.raw_user_meta_data->>'display_name'), ''),
                split_part(COALESCE(NEW.email, NEW.id::text), '@', 1)
            ),
            NULLIF(TRIM(NEW.raw_user_meta_data->>'phone'), '')
        )
        ON CONFLICT (id) DO UPDATE SET
            email = EXCLUDED.email,
            display_name = COALESCE(EXCLUDED.display_name, customers.display_name),
            phone = COALESCE(EXCLUDED.phone, customers.phone),
            updated_at = NOW();

        INSERT INTO public.wallets (owner_type, owner_id)
        VALUES ('customer', NEW.id)
        ON CONFLICT (owner_type, owner_id) DO NOTHING;
    END IF;

    RETURN NEW;
END;
$$;

-- Ensure trigger exists on auth.users
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Allow wallet creation for a customer's own wallet (signup / self-heal)
DROP POLICY IF EXISTS "Customers can create own wallet" ON public.wallets;
CREATE POLICY "Customers can create own wallet"
    ON public.wallets FOR INSERT
    WITH CHECK (
        owner_type = 'customer'
        AND owner_id = auth.uid()
    );

-- Self-heal: if a customer row is missing after auth, allow insert of own profile
DROP POLICY IF EXISTS "Customers can insert own profile on signup" ON public.customers;
CREATE POLICY "Customers can insert own profile on signup"
    ON public.customers FOR INSERT
    WITH CHECK (id = auth.uid());

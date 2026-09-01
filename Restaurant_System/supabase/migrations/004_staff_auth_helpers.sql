-- Staff login hints (email lookup before password check) and owner delete policy.

CREATE OR REPLACE FUNCTION get_staff_login_hint(p_email TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  rec profiles%ROWTYPE;
BEGIN
  SELECT * INTO rec
  FROM profiles
  WHERE lower(email) = lower(trim(p_email))
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  RETURN jsonb_build_object(
    'found', true,
    'status', rec.status,
    'role', rec.role
  );
END;
$$;

GRANT EXECUTE ON FUNCTION get_staff_login_hint(TEXT) TO anon, authenticated;

CREATE POLICY "Owners can delete staff in restaurant"
    ON profiles FOR DELETE
    USING (
        restaurant_id = get_user_restaurant_id()
        AND user_has_permission('staff.manage')
        AND id <> auth.uid()
    );

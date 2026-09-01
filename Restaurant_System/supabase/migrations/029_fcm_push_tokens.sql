-- ============================================================================
-- Phase 8b — FCM token cleanup + push trigger helper
-- Migration: 029_fcm_push_tokens.sql
-- ============================================================================

-- Deactivate placeholder UUID tokens after real FCM token is registered.
CREATE OR REPLACE FUNCTION deactivate_legacy_notification_tokens(
    p_user_type TEXT,
    p_user_id UUID,
    p_keep_token TEXT
)
RETURNS VOID AS $$
BEGIN
    UPDATE notification_tokens
    SET is_active = FALSE, updated_at = NOW()
    WHERE user_type = p_user_type
      AND user_id = p_user_id
      AND token <> p_keep_token
      AND char_length(token) < 80;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Rider token registration also retires legacy placeholders.
CREATE OR REPLACE FUNCTION register_driver_notification_token(
    p_rider_id UUID,
    p_token TEXT,
    p_platform TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM riders WHERE id = p_rider_id) THEN
        RAISE EXCEPTION 'Invalid rider id';
    END IF;

    INSERT INTO notification_tokens (
        user_type, user_id, token, platform, is_active, last_used_at
    )
    VALUES ('driver', p_rider_id, p_token, p_platform, TRUE, NOW())
    ON CONFLICT (user_type, user_id, token)
    DO UPDATE SET
        is_active = TRUE,
        last_used_at = NOW(),
        platform = EXCLUDED.platform;

    IF char_length(p_token) > 80 THEN
        PERFORM deactivate_legacy_notification_tokens('driver', p_rider_id, p_token);
    END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION deactivate_legacy_notification_tokens(TEXT, UUID, TEXT)
    TO anon, authenticated;

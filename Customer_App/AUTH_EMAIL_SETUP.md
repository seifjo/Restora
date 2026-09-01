# Email confirmation setup (Customer App)

## Why you saw `localhost:3000`

Supabase sends a confirmation link that redirects to your app's URL after verifying the email.
By default that URL is `http://localhost:3000`, which **only works on your PC** — not on a phone.

The app is now configured to use a **mobile deep link** instead:

```
com.restora.restora_customer://login-callback/
```

## One-time Supabase Dashboard setup (required)

1. Open [Supabase Dashboard](https://supabase.com/dashboard) → your project
2. Go to **Authentication** → **URL Configuration**
3. Set **Site URL** to:
   ```
   com.restora.restora_customer://login-callback/
   ```
4. Under **Redirect URLs**, add this line (if not already there):
   ```
   com.restora.restora_customer://login-callback/**
   ```
5. Click **Save**

## Rebuild the app (required after code change)

Deep links are registered in Android/iOS native config. You must **fully restart** the app:

```bash
cd Customer_App
flutter run
```

Do not rely on hot reload — stop the app and run again.

## If you already clicked the old link

The email was likely **already confirmed** on Supabase's server before the browser failed.

1. Open Restora on your phone
2. **Sign in** with the same email and password you used to sign up
3. You should enter the app normally

If sign-in says email is not confirmed, tap **Resend confirmation email** on the login screen (after the rebuild + Supabase URL setup above).

## Test the fixed flow

1. Sign up with a **new email** (or delete the old user in Supabase → Authentication → Users)
2. Open the confirmation email on your phone
3. Tap **Confirm email address**
4. Android should offer **Open with Restora** (or open the app automatically)
5. You land signed in inside the app

## Optional: skip email confirmation for development

Supabase → **Authentication** → **Providers** → **Email** → turn off **Confirm email**

Only use this for local testing, not production.

## "Too many emails sent" (rate limit)

Supabase limits how many confirmation emails can be sent per hour (default ~2/hour on free tier).

If you hit this while testing:

1. **Try signing in** — your account may already exist from an earlier attempt
2. Wait **~1 hour**, then sign up again or use **Resend confirmation** on login
3. For faster testing, disable **Confirm email** in Supabase (see above)
4. Or delete the test user: **Authentication** → **Users** → delete → sign up fresh

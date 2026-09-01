# Restora Support Center

Desktop web workspace for support agents handling customer, rider and merchant
conversations. It runs against the same Supabase project as RESTORA, DELIVERY,
CUSTOMER and MASTER ADMIN — no separate backend and no duplicated user data.

## Requirements

- Flutter 3.41 or newer
- Supabase project with migrations `034`–`037`, `046`, `048` and `049` applied
  (`Restaurant_System/supabase/migrations/`)

## Configuration

Create `.env` in this folder:

```env
SUPABASE_URL=https://<project>.supabase.co
SUPABASE_ANON_KEY=<publishable key>
APP_NAME=Restora Support Center
BOC_URL=http://localhost:6729
```

`BOC_URL` points at the [Back-Office Console](../Back_Office/README.md). When
set, a "Back Office" button appears in the top bar and opens it in a new tab;
leave it empty to hide the launcher.

Only the publishable (anon) key belongs here. The service-role key must never
be used by this app — every privileged operation goes through a
`SECURITY DEFINER` RPC that re-checks the caller's support role in the database.

## Run and build

```bash
flutter pub get
flutter run -d chrome      # development
flutter build web --release
```

The release output in `build/web` is a static bundle, deployable to any host
(for example `support.yourdomain.com`).

## Granting an agent access

Agents cannot self-register. A support manager or platform admin inserts an
invite, and a database trigger promotes the user into `support_agents` the
first time they sign up with that email:

```sql
INSERT INTO support_agent_invites
    (email, display_name, role, max_concurrent_chats, queue_keys)
VALUES
    ('agent@example.com', 'Agent Name', 'agent', 5,
     '["customer_support","rider_support"]');
```

Roles: `agent`, `senior_agent`, `supervisor`, `manager`, `admin`.

The agent then opens the Support Center, chooses **First time? Activate
invite**, and sets a password with their invited email address.

## Layout

The console is a dark chrome around a light working area: a top bar with the
real connection state and the agent's chat capacity, an icon rail, and a
multi-tab workspace. Tabs keep their own state, so a half-filled search
survives taking a case and coming back.

| Rail item | Contents |
| --- | --- |
| Workbench | Active and closed chats, the Unresolved Only filter, chat and context panels |
| Case Search | Wide filter grid, saved searches, results table with FAQ breadcrumbs |
| My Case | Seven work buckets with live counts, private tags and notes, SLA countdowns |
| My Message | Callback, system, SMS, reminder and outbound-result channels with unread counts |
| Settings | Presence, maximum concurrent chats, quick replies |

Opening a case from any table opens it as its own closable tab, showing the
chat timeline beside the requester, order and delivery context.

## Source map

| File | Responsibility |
| --- | --- |
| `lib/main.dart` | Bootstrap, Supabase init, auth gate |
| `lib/config.dart` | Environment, timeouts, error and duration formatting |
| `lib/theme.dart` | Light dense call-centre palette and status colours |
| `lib/models.dart` | Typed mapping of the chat RPC payloads |
| `lib/case_models.dart` | FAQ tree, case rows, buckets, messages, saved searches |
| `lib/support_service.dart` | Every backend call and the realtime subscriptions |
| `lib/screens/shell_screen.dart` | Top bar, connection state, icon rail, tab host |
| `lib/screens/workspace_tabs.dart` | Multi-tab workspace that keeps tab state alive |
| `lib/screens/workbench_screen.dart` | Active and closed chats beside the chat panels |
| `lib/screens/case_search_screen.dart` | Filter grid, saved searches, results table |
| `lib/screens/my_case_screen.dart` | The seven work buckets, tags and notes |
| `lib/screens/my_message_screen.dart` | Callback, system, SMS and reminder channels |
| `lib/screens/case_detail_screen.dart` | One case opened in its own tab |
| `lib/screens/settings_screen.dart` | Presence, chat limit, quick replies |
| `lib/screens/workspace_panels.dart` | Chat panel and context panel |
| `lib/screens/workspace_dialogs.dart` | Ticket, transfer, escalation and note dialogs |
| `lib/widgets/case_table.dart` | Dense sortable table with a sticky header |
| `lib/widgets/filter_bar.dart` | Filter fields, FAQ picker, counted tabs |

## Notes on behaviour

- The inbox and open conversation both subscribe to Supabase Realtime, with a
  20-second poll as a fallback if the socket drops silently.
- Message sends carry a `client_nonce`, so retrying after a network failure
  cannot post a duplicate. Failed sends restore the text to the composer.
- Internal notes are rendered inline with the chat but visually separated, and
  the database has no policy that exposes them to customers, riders or
  merchants.

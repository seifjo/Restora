# Restora Back-Office Console (BOC)

A standalone Flutter web console for looking up the records behind the
platform: customers, orders, riders, merchants, and the rider document vault.
It is a **read model plus one write** — everything is browse-and-inspect except
approving or rejecting a rider's documents.

Agents reach it from the Support Center top bar ("Back Office"), which opens
this app in a new tab.

## Access

Sign in with an existing Supabase account. Access is decided in the database,
not in this app: `boc_bootstrap()` admits **platform admins** and **active
support agents** and rejects everyone else, so a customer's credentials will
not open the console even though they are valid Supabase credentials.

Approving or rejecting documents additionally requires a **platform admin** or
a support **supervisor/manager**. Ordinary agents can look but not decide.

## Setup

```bash
cp .env.example .env      # fill in SUPABASE_URL and SUPABASE_ANON_KEY
flutter pub get
flutter run -d chrome --web-port 6729
```

The Support Center reads `BOC_URL` from its own `.env` to decide whether to
show the launcher, so keep the port stable (or set `BOC_URL` to wherever this
is deployed).

## Backend

Everything is in `supabase/migrations/048_boc_and_rider_documents.sql`. Apply
it after `047`. It creates:

- `rider_documents` — one current row per rider per document kind, plus the
  superseded history, with the review decision, reviewer and note.
- The private `rider-documents` storage bucket. Riders may write only into
  their own folder; only back-office staff may read. Files are never public,
  so the console fetches ten-minute signed URLs to display them.
- `boc_bootstrap`, `boc_overview` and the `boc_list_*` / `boc_get_*` browsers.
  Each browser takes a search string, filters, and a page, and repeats
  `total_count` on every row for the pager.
- `submit_rider_document` and `get_rider_documents`, granted to `anon` and
  called by the rider app.
- `review_rider_document`, which refuses to reject a document without a reason
  so the rider always learns what to fix.

## Layout

| Section | What it answers |
| --- | --- |
| Overview | How many customers, orders, riders and merchants exist, and how many documents are waiting |
| Customers | Who they are, order count, lifetime spend, addresses, past orders, support cases |
| Orders | Reference, parties, money, line items and payment records |
| Riders | Account and presence, document checklist with review, delivery history |
| Merchants | Contact details, attached riders, recent orders and revenue |
| Rider documents | The review queue: open an upload, approve it or reject it with a reason |

Records open in a right-hand panel and cross-link: an order inside a customer
opens the order panel, a rider inside a merchant opens the rider panel.

## Source map

| File | Role |
| --- | --- |
| `lib/main.dart`, `lib/app.dart` | Bootstrap, config guard, session restore |
| `lib/config.dart` | Environment, formatting, error translation |
| `lib/theme.dart` | Light back-office palette |
| `lib/models.dart` | Session identity, paging, document kinds |
| `lib/boc_service.dart` | Every `boc_*` call and signed-URL creation |
| `lib/widgets/record_browser.dart` | Filter strip, dense table, pager |
| `lib/widgets/ui.dart` | Status pills, cards, key/value rows, dropdowns |
| `lib/screens/shell_screen.dart` | Top bar and navigation rail |
| `lib/screens/overview_screen.dart` | Landing counts |
| `lib/screens/*_screen.dart` | The five browsers |
| `lib/screens/record_details.dart` | The four record panels |
| `lib/screens/document_viewer.dart` | Image viewer with approve/reject |

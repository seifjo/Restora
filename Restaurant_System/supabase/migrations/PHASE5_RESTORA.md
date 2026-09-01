# Phase 5 — Restora customer platform ✅ Complete

## Delivered

| Feature | Where |
|---------|--------|
| Checkout `pickup` → `takeaway` fix | `Customer_App/lib/utils/checkout_errors.dart` |
| Delivery profile (fees, min order, branding, featured) | Restora → `/owner/delivery-profile` |
| Logo/cover upload → `restaurant-assets` bucket | `image_upload_service.dart` + migrations 026/027 |
| Coupons CRUD | Restora → `/owner/coupons` |
| Order Accept/Reject | Restora Orders + Kitchen Display |
| Customer app browse, cart, checkout, orders, profile | `Customer_App/` |
| Branding URL sync from storage when DB empty | `restaurant_branding_service.dart` |
| Cart persistence, notifications, language, saved cards | Customer App settings |

## Migrations to apply

- `026_restaurant_assets_branding.sql`
- `027_restaurant_branding_sync.sql`

## Workflow

```
Owner → Delivery profile / Coupons
Customer app → browse → checkout → create_customer_order
Restora → Kitchen Display → Accept → Prepare → Ready
Delivra rider → pickup → deliver
Customer → order detail → live driver location (Phase 6)
```

## Next: Phase 6 — Delivra

See `PHASE6_DELIVRA.md`

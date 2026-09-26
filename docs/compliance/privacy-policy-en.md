# Privacy Policy — WalkTogether

**Effective date:** 26 September 2026  
**Controller:** WalkTogether (contact: support@walktogether.app)

This Privacy Policy explains how WalkTogether (“we”, “the app”) collects, uses and discloses personal data under Hong Kong’s Personal Data (Privacy) Ordinance (PDPO). A Traditional Chinese (Hong Kong) version is available in `privacy-policy-zh-HK.md`. The Personal Information Collection Statement (PICS) is in `pics-en.md` / `pics-zh-HK.md`.

## 1. What we collect

- **Account:** Sign in with Apple or email one-time codes; display name, handle, avatar preset, bio, language.
- **Walk progress:** geohash-7 **cells** (~150 m) and the **day** you visited them. We do **not** store GPS traces, continuous paths or precise coordinates of your walks on our servers.
- **Itinerary planning (with consent):** a start point rounded on device to about 100 m, preferences (time, interests, group type, modes), and an optional short note.
- **Social:** routes you publish, likes, saves, follows, blocks, reports, group membership and shared cell progress when you opt in.
- **Purchases (later):** App Store transaction identifiers to credit AI plans; purchased credits do not expire.
- **Diagnostics:** crash reports (no advertising ID) and privacy-preserving analytics events that exclude coordinates and free text.

## 2. Where processing happens

- **Supabase** hosts authentication, database and Edge Functions in **Singapore** (no Hong Kong region available).
- **Microsoft Azure** (Southeast Asia / other supported regions for Content Safety) powers itinerary generation and text moderation. Azure may apply **abuse monitoring** on API use. We call Azure OpenAI with `store: false` so prompts/responses are not retained for model training by that API configuration.
- Open weather and transit live data may be requested from Hong Kong public APIs (e.g. HKO, operator arrival APIs) from the device or server.

## 3. Purposes

Provide the map and progress features; sync explored cells; optional group sharing; AI walking plans; moderated route sharing; security, fraud and abuse prevention; App Store compliance (including account deletion and Apple token revocation).

## 4. Sharing

We do not sell personal data. We share with processors (Supabase, Azure, analytics/crash vendors) under contracts; with group members only for cells you choose to share; with the public when you publish a route; and when required by law.

## 5. Retention

Account data until you delete the account. Cells and social content until deletion or removal. AI usage logs retained for cost and abuse controls for a limited operational period. Backups follow Supabase retention (production uses point-in-time recovery on the Pro plan).

## 6. Your rights (PDPO)

Access and correction of personal data; withdraw AI consent; export your data in-app; delete your account (which revokes Sign in with Apple tokens when you provide a fresh authorization code, deletes storage objects, and cascades database rows). Contact support@walktogether.app.

## 7. Children

WalkTogether is not directed at children under 13. Do not use the app if you are under the age required in your jurisdiction.

## 8. Changes

We will update this policy in-app and on our website when material changes occur.

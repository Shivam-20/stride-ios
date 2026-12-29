# Stride Plus cloud service (deployment scaffold)

This is the optional backend for Stride 2.1, using Node.js 22+, Express, MySQL 8, Sign in with Apple, and Apple's App Store Server Library. It is not a hosted service. Eleven archive, group validation and mocked group-access unit tests pass; live authentication, StoreKit, database, and network integration tests still need to be run in staging. No credentials or configured cloud storage ship with this project.

## Setup

1. Create a dedicated MySQL database and restricted service account. Run `mysql -u root -p < schema.sql` using an authorized administrator. Grant the runtime account only SELECT, INSERT, UPDATE, DELETE on the Stride database, no administrative privileges. Set the MySQL packet limit appropriately for the 10 MiB archive cap.
2. Install Node.js 22 or newer. From this directory:

   ```sh
   npm install
   npm test
   npm run check
   cp .env.example .env
   ```

   Review and lock dependencies before deployment. Do not commit the .env or private keys.
3. In your Apple developer account, register the unique bundle identifier, enable Sign in with Apple and in-app purchase, and create the corresponding app in App Store Connect. Configure an auto-renewable subscription group with monthly and yearly products, prices, localization, and the required agreements, tax and banking information.
4. Create a Sign in with Apple private key and a separate In-App Purchase integration key for App Store Server API. Fill in the key IDs, team/issuer IDs, private key file paths, bundle ID, and exact product IDs in .env. Retrieve the current Apple root CA files from Apple's certificate authority page (https://www.apple.com/certificateauthority/) as required by Apple's server library. Provide comma-separated absolute paths in APPLE_ROOT_CA_FILES. Use Sandbox for staging; use Production and the numeric App Store app ID for release. Keep the environments separate.
5. Generate two independent random 32-byte secrets with `openssl rand -base64 32`. Set the account-ID HMAC key and refresh-token encryption key separately in a secure secret store. Preserve the account-ID key: changing it without migrating existing account bindings breaks restore.
6. Set DB credentials; remote MySQL connections require a trusted TLS CA in DB_TLS_CA_FILE. Bind Node locally and run `npm start` behind a trusted HTTPS reverse proxy. If exactly one trusted proxy is present, set TRUST_PROXY=1. Set upload limit of at least 12 MiB and an appropriate timeout. Do not permit public access to the unencrypted internal listener.
7. In Xcode select your own team and app bundle identifier. Add Sign in with Apple and In-App Purchase capabilities under Signing & Capabilities. Fill out the five previously blank configuration strings in Stride/Info.plist: StrideCloudAPIURL (HTTPS origin or base path), StrideMonthlyProductID, StrideAnnualProductID, StridePrivacyPolicyURL, StrideTermsURL. Product IDs must match the server. Supply actual public privacy and terms documents before enabling purchases.

## API

| Method | Path | Purpose |
|---|---|---|
| GET | /healthz | Process health (not DB/Apple readiness) |
| POST | /v1/auth/challenge | Single-use, five-minute login nonce |
| POST | /v1/auth/apple | Verify Apple ID token and authorization code; create session |
| POST | /v1/auth/logout | Revoke current session |
| POST | /v1/cloud/sync | Verify active subscription and account; merge archive |
| POST | /v1/groups/action | Invite-only groups; create, join, list, board, publish/withdraw weekly total, leave/delete group, rotate invite |
| DELETE | /v1/cloud/account | Revoke Apple login and delete cloud account/archive |

Authentication uses hashed opaque session tokens (30 days). Apple ID identity tokens use Apple JWKS, nonce and audience validation. The server exchanges the single-use authorization code and stores an AES-GCM-encrypted refresh token to support account revocation. Subscription verification uses the official Apple library and a current subscription status lookup, with signed proof bound to the account UUID. No client-claimed Premium flag is accepted.

Each sync exchanges the full local archive. MySQL row locking serializes concurrent merges; immutable workouts use UUIDs, deletions win through tombstones, and daily readings use date/device IDs and latest observations. Daily totals from different phones are not summed, to avoid double counting overlapping step observations. The service limits archives to 10 MiB, request bodies to 12 MiB, and validates fitness data before saving. Large-history incremental sync is a future improvement. A failed sync never deletes local data, and users can stop future uploads independently of retaining/deleting already-saved cloud data.

## Private groups migration and privacy

Re-run `schema.sql` (against the intended Stride database, after reviewing and backing up your deployment). It adds `stride_groups` and `stride_group_members` with account/group foreign keys and cascades. No destructive ALTER is required by this release. Current schema defaults to the database name `stride`; change explicitly for another deployment.

The group endpoint accepts an authenticated command with `action`. Create/join/board/publish/invite additionally require a StoreKit transaction JWS linked to the account and a current Plus entitlement. List/clear/leave deliberately remain available to authenticated users after subscription expiration. All writes use SQL parameters and transactions; invite codes are cryptographically random, only hashed in MySQL, and can be rotated by the owner. Only members can access the group, and the owner can delete it. Groups are limited to 20 members and an account may join at most 10 groups.

Publishing requires explicit `confirmShare: true`, an exact current Monday UTC week label, and a bounded integer weekly total. The endpoint persists only nickname and current weekly step total, not a route, daily archive or personal Apple account ID in the response. Group names and nicknames are user-entered content. Totals are self-reported (not suitable for prizes or verification). Withdrawal clears the total; leaving and account deletion cascade memberships. Owners' account deletion also deletes their groups. Prior week totals are not returned; schedule a retention job to clear old scores and delete old backups per policy. Build abuse handling, member removal/transfer and integration testing before broader social rollout.

## Production requirements

Do not make subscriptions available before the service is tested and operational. This is an initial implementation, not a production security or App Review certification. In addition to the staged integration tests in the main README:

- Use managed secret storage, TLS, encrypted database volumes and backups, least-privilege accounts, restricted network access, backup/restore drills, monitoring and data-retention controls. The archive is not end-to-end encrypted; the server can read it to merge records. Never log fitness data, GPS coordinates, authentication tokens, or purchase receipts.
- Publish a privacy policy describing fitness data, location, sign-in, billing, retention and deletion, and complete App Store data disclosures. Apple guideline 5.1.3(ii) prohibits storing personal health information in iCloud; this service uses its own database, not iCloud.
- Document how backups are securely deleted on the stated schedule, how expired subscriptions' cloud archives are retained/deleted, and how users can access support. Auth challenge/session cleanup should run periodically. Add shared rate limiting for multi-instance deployment and operational recovery for interrupted account deletion (a process termination can leave the deleting flag set; only authorized operators should recover a verified deletion workflow).
- Test account deletion and subscription expiration, access control, consent, Apple key rotation, storage limits, restore, offline use, and adversarial inputs. Sign-out or disabling sync stops future uploads; a request already accepted by the service may complete.
- Confirm production StoreKit and Apple Sign In configuration, App Review compliance, real localized billing periods and prices, and security testing. Account removal does not cancel Apple billing; users manage subscriptions in Apple settings.

## References

- https://developer.apple.com/app-store/review/guidelines/
- https://developer.apple.com/documentation/storekit
- https://developer.apple.com/documentation/appstoreserverapi
- https://developer.apple.com/documentation/signinwithapplerestapi
- https://github.com/apple/app-store-server-library-node

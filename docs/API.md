# PNEHOMES AR — Mobile API

Base URL: `https://live.pnehomes.com/api/v1` (local: `http://localhost:8000/api/v1`)

- JSON only. Every response, including errors, is JSON, whatever `Accept` header is sent.
- Authentication is a bearer token from `POST /auth/login`: `Authorization: Bearer <token>`.
- Dashboard session cookies are not accepted by the API, and API tokens do not open the dashboard.
- A user only ever sees models that are **published and assigned to them**. Anything else answers `404`, never `403`, so IDs cannot be probed.

## Endpoints

| Method | Path | Auth | Purpose |
|---|---|---|---|
| POST | `/auth/login` | none | Exchange email and password for a token |
| POST | `/auth/logout` | token | Revoke the current token |
| GET | `/me` | token | The signed-in user |
| GET | `/models` | token | Assigned, published models (paginated) |
| GET | `/models/{id}` | token | One model |
| GET | `/models/{id}/thumbnail` | token | Thumbnail image |
| GET | `/models/{id}/walk-map` | token | Walls and floors for the walk-through |
| GET | `/models/{id}/download` | token | A short-lived signed URL for the GLB |
| GET | `/models/{id}/file?...` | signature | The GLB itself. Supports `Range` |

## Errors

Every non-2xx response has this shape. `errors` appears only for validation failures.

```json
{
  "message": "The email field must be a valid email address. (and 2 more errors)",
  "code": "validation_failed",
  "errors": {
    "email": ["The email field must be a valid email address."],
    "password": ["The password field is required."],
    "device_name": ["The device name field is required."]
  }
}
```

| HTTP | `code` | Meaning | What the app should do |
|---|---|---|---|
| 401 | `invalid_credentials` | Wrong email or password (same answer for both) | Show the message on the sign-in form |
| 401 | `unauthenticated` | Missing, revoked or unknown token | Clear the stored token and return to sign-in |
| 403 | `account_inactive` | The account was deactivated | Sign out and show the message |
| 403 | `invalid_signature` | Download link expired or altered | Request a new link from `/models/{id}/download` |
| 403 | `forbidden` | Not allowed | Show the message |
| 404 | `not_found` | Unknown, unassigned, unpublished or deleted | Remove the model from local lists and cache |
| 422 | `validation_failed` | Bad input; see `errors` | Show field errors |
| 429 | `too_many_requests` | Rate limit; see `Retry-After` header (seconds) | Wait, then retry |
| 500 | `server_error` | Server fault | Show a generic error with a retry option |

## Rate limits

| Scope | Default | Config |
|---|---|---|
| Login, per email address and IP | 5 per minute | `API_LOGIN_RATE_LIMIT` |
| All other calls, per user | 120 per minute | `API_RATE_LIMIT` |
| The signed file URL | not limited | |

Limited responses carry `Retry-After`, `X-RateLimit-Limit` and `X-RateLimit-Remaining`. The signed file URL is not rate limited, so Range resumes are never throttled.

---

## POST /auth/login

| Field | Type | Rules |
|---|---|---|
| `email` | string | required, email. Case-insensitive |
| `password` | string | required |
| `device_name` | string | required, max 100. Labels the token, for example `Pixel 9` |

```bash
curl -X POST https://live.pnehomes.com/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"client@example.com","password":"…","device_name":"Pixel 9"}'
```

`200 OK`

```json
{
  "token": "7|Qx1…",
  "token_type": "Bearer",
  "user": { "id": 2, "name": "Layla Haddad", "email": "demo1@pnehomes.test", "role": "user" }
}
```

Failures: `401 invalid_credentials`, `403 account_inactive`, `422 validation_failed`, `429 too_many_requests`.

Notes:

- Each login creates a separate token, so signing out on one device leaves the others signed in.
- Tokens do not expire on a timer. They end when the user signs out, when an admin deactivates the user, when the password changes by any route (an admin resets it, or the user changes or resets their own in the dashboard), or when the user is deleted. In each of those cases all of that user's tokens are deleted.
- Admin accounts can sign in to the app as well, and see only models assigned to them.

## POST /auth/logout

Revokes the token used for the request. `204 No Content`.

## GET /me

`200 OK`

```json
{ "data": { "id": 2, "name": "Layla Haddad", "email": "demo1@pnehomes.test", "role": "user" } }
```

## GET /models

| Query | Default | Rules |
|---|---|---|
| `page` | 1 | integer ≥ 1 |
| `per_page` | 20 | integer 1–50 |

Ordered by name. `200 OK`

```json
{
  "data": [
    {
      "id": 1,
      "name": "Cedar Villa",
      "description": "Four-bedroom villa with a double-height living room.",
      "bedrooms": 4,
      "area_sqm": 320,
      "scale_note": "1 unit = 1 metre",
      "file_size": 936,
      "checksum_sha256": "be9819fa0e53eda231deeb8844767b2cd4297a2bc83a52aa3d5a93b9a76376bc",
      "is_large_for_ar": false,
      "thumbnail_url": null,
      "published_at": "2026-11-29T17:23:00+00:00",
      "updated_at": "2026-11-29T17:23:00+00:00"
    }
  ],
  "links": { "first": "…?page=1", "last": "…?page=1", "prev": null, "next": null },
  "meta": { "current_page": 1, "from": 1, "last_page": 1, "per_page": 20, "to": 1, "total": 1 }
}
```

| Field | Notes |
|---|---|
| `file_size` | Bytes of the file the app will download. For large uploads this is the server's phone-sized copy, not the original export. Show it before download and compare with free storage |
| `checksum_sha256` | Lowercase hex of that same file. Re-download only when it differs from the cached copy's. It changes when an admin replaces the file or the server re-optimises it |
| `is_large_for_ar` | `true` above the server's threshold (150 MB by default). Warn before opening AR |
| `thumbnail_url` | `null` when there is none. Needs the bearer token. The `v` query value changes when the image changes, so the URL is safe as a cache key |
| `hd` | `null`, or `{ "size": 152793192, "checksum_sha256": "…" }` when the server has a sharper copy for the 3D view. See "HD copy" below |
| `walk_map` | `null`, or `{ "url": "…", "size": 1583908 }` when the server has made a walk map for this exact file. See below |
| `bedrooms`, `area_sqm`, `scale_note`, `description` | Optional, may be `null` |

## GET /models/{id}

`200 OK` with `{ "data": { …same fields… } }`. `404 not_found` if the model is not assigned to the caller, not published, or deleted. An `id` that is not a whole number of at most 15 digits is also `404`.

## GET /models/{id}/thumbnail

The image bytes (`image/jpeg`, `image/png` or `image/webp`) with `Cache-Control: private, max-age=86400`. `404` when the model has no thumbnail or is not visible to the caller.

## HD copy

Large models have two downloadable files:

| | Standard (light) | HD |
|---|---|---|
| Described by | `file_size`, `checksum_sha256` | `hd.size`, `hd.checksum_sha256` |
| Link | `GET /models/{id}/download` | `GET /models/{id}/download?variant=hd` |
| Textures | PNG/JPEG/WebP, up to 256 px | KTX2 (Basis ETC1S), up to 512 px by default |
| Readable by | The 3D view and both AR loaders | The 3D view only (`KHR_texture_basisu`) |

- The standard file is always needed for AR. The HD file is an optional extra for the 3D view.
- `?variant=hd` answers `404` when there is no HD copy. The response has the same shape as the standard one, with `"variant": "hd"`.
- The variant is part of the signed file URL; adding it to a standard link invalidates the signature.
- Small models (20 MB or less) are sent as uploaded and have no HD copy.

## GET /models/{id}/walk-map

The model's walls, floors and stairs as a small set of triangles, so the app's walk-through can stop at walls and climb stairs. Needs the bearer token. `404` when there is no map for the current file or the model is not visible to the caller.

- The map belongs to one version of the file: it is offered only while `checksum_sha256` is the file it was made from. Fetch it once per downloaded file and keep it beside that file.
- It is optional. Without it the app still walks, passing through things.
- Typical size: 1 to 3 MB.

Format, little-endian:

| Bytes | Content |
|---|---|
| 0–3 | `PNEC` |
| 4–7 | version, `1` (uint32) |
| 8–11 | vertex count (uint32) |
| 12–15 | triangle count (uint32) |
| 16–39 | bounds: min x, y, z then max x, y, z (float32) |
| then | positions: 3 × float32 per vertex, in metres, in the model's own axes (Y up) |
| then | triangles: 3 × uint32 vertex indices each |

## GET /models/{id}/download

Returns where to fetch the GLB. `200 OK`

```json
{
  "data": {
    "url": "https://live.pnehomes.com/api/v1/models/1/file?expires=1795981737&user=2&signature=…",
    "expires_at": "2026-11-29T19:48:57+00:00",
    "filename": "cedar-villa.glb",
    "size": 936,
    "checksum_sha256": "be9819fa0e53eda231deeb8844767b2cd4297a2bc83a52aa3d5a93b9a76376bc",
    "content_type": "model/gltf-binary"
  }
}
```

- The URL is valid for 120 minutes by default (`API_DOWNLOAD_URL_TTL`, in minutes).
- Treat the URL as opaque. Changing any part of it, including `user` or `expires`, invalidates the signature.
- The storage path never appears in it.

## GET /models/{id}/file (the signed URL)

Fetch it exactly as returned. **Do not send the bearer token**; the signature is the authorisation, so a platform background downloader can use it directly.

A valid signature alone is not enough. On every request the server re-checks that the user named in the URL is still active and that the model is still published and assigned to them. Unassigning, unpublishing, deleting or deactivating therefore stops links that were already handed out.

Response headers:

| Header | Value |
|---|---|
| `Content-Type` | `model/gltf-binary` |
| `Content-Disposition` | `attachment; filename=…` |
| `Accept-Ranges` | `bytes` |
| `ETag` | `"<checksum_sha256>"` |
| `Cache-Control` | `private, no-store` |

### Resuming with Range

```bash
curl -H 'Range: bytes=1048576-' -o model.part '<signed url>'
```

```
HTTP/1.1 206 Partial Content
Content-Range: bytes 1048576-41943039/41943040
Content-Length: 40894464
```

Recommended client flow:

1. Call `/models/{id}/download`; note `size` and `checksum_sha256`.
2. Download the URL to a temporary file. On interruption, continue with `Range: bytes=<bytes already saved>-`.
3. If the link has expired (`403 invalid_signature`), call `/models/{id}/download` again and continue with the new URL **only if `checksum_sha256` is unchanged**. If it changed, the file was replaced: discard the partial file and start over.
4. When complete, verify the SHA-256 of the file against `checksum_sha256` before using it.

Failures: `403 invalid_signature` (expired or altered), `403 account_inactive`, `404 not_found` (access removed or model gone).

In production the bytes are sent by nginx (`X-Accel-Redirect`), which handles single-range requests, `If-Range` and `416 Range Not Satisfiable`. In local development PHP streams the file; it supports the same single-range requests, but answers an out-of-bounds range with the full file instead of `416`.

---

## Not part of this API

- There is no registration, password reset or profile editing endpoint. Admins create users and reset passwords in the dashboard.
- Uploading models is dashboard-only and uses session authentication, not this API.

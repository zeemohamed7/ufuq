# Profile photos

Students and coordinators can select a photo from Edit profile. Photos are re-encoded as JPEG with orientation applied, original EXIF metadata omitted, a longest edge of 512 pixels and a maximum upload size of 3 MiB. The original selection must be at most 20 MiB. The photo is saved immediately after selection; other profile fields use their existing Save changes action. The avatar camera control opens a menu with Replace photo and Delete photo (Add photo when no image exists). Delete photo asks for confirmation, deletes the avatar metadata and restores initials after the server write succeeds. Photo removal and coordinator description saving were additionally enabled on 25 December 2026 at 00:47 Bahrain time.

## Cloudinary presets

Create these in cloud `hkzrvbvf`:

| Role | Unsigned preset |
| --- | --- |
| Student | `ufuq_student_avatar_unsigned` |
| Coordinator | `ufuq_coordinator_avatar_unsigned` |

For both presets:

- Signing mode: **Unsigned**.
- Resource type: image, public upload delivery.
- Allowed formats: `jpg`.
- Maximum file size: **3 MiB** (3145728 bytes).
- Allow the client-supplied public ID (`disallow_public_id: false`).
- Leave additional folder/public-ID prefixes empty. The app supplies `avatars/{uid}/{randomUUID}` as the complete public ID. In dynamic folder mode, an asset folder may be used for organisation only; it must not add a public-ID prefix.
- No incoming transformation is required; the app already resizes and re-encodes the image.

The names are public configuration, not credentials. Never put an API secret in the app. Public profile photos are separate from private submission evidence.

## Firestore

The avatar rules were deployed to `ufuq-afa76` on 25 December 2026 at 00:34 Bahrain time, using the live 24 December 17:38 release as the baseline. They permit only active student/coordinator owners, validate image ownership and exact Cloudinary delivery metadata, and reject changes to roles, status, email and other account fields. Existing live permissions are preserved. The shared Cloudinary JPEG checks were extracted without changing cover-image validation to stay within the compiled rules size limit. The exact deployment candidate passed 14 avatar and opportunity permission tests, and the published source was fetched and verified afterward.

Cloudinary uploads cannot be atomically committed with Firestore. A failed metadata save does not update the displayed account photo; the uploaded asset can remain unused. Old assets are not deleted by the client.

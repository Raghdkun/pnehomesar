# PNEHOMES AR — Testing

## What is tested automatically

| Suite | Command (from) | Covers |
|---|---|---|
| Backend | `composer test` (`backend/`) | Pint, Larastan, 302 Pest tests: auth, roles, chunked upload, resume, queue assembly, optimisation, assignments, API access rules, signed downloads, recovery of stuck work |
| Dashboard | `composer ci:check` (`backend/`) | Adds frontend lint, formatting and TypeScript |
| Dashboard, in a browser | `npm run test:e2e` (`backend/`) | 17 Playwright tests on the real pages: sign-in, access rules, create user, chunked upload, publish, assign, list search, confirmations, delete, and the mobile API seen from outside |
| Mobile | `flutter analyze` and `flutter test` (`mobile/`) | 238 tests: repositories, state, sign-in, model list, download and cache, 3D viewer screen, AR screen logic with a fake AR session |
| Mobile, on a device or simulator | `flutter test integration_test -d <device-id>` (`mobile/`) | Sign in, list, detail, sign out with a mocked API |

The backend tests need the `postgres` dev container running.

## What cannot be tested automatically

AR needs a real camera, real motion sensors and a real room. A simulator or emulator reports "AR not supported", so there the app hides the AR buttons, which is itself the correct behaviour but tests nothing else.

**Never run on any device so far:** the AR camera view, surface detection, model placement, AR gestures, the camera permission dialogs, and anything at all on Android beyond compiling.

The AR screen's own logic (permission states, hints, scale and rotation maths, reposition, reset, failure handling) is covered by widget tests using a fake AR session. Those tests prove the app reacts correctly to what the AR plugin reports. They do not prove the plugin reports it.

## Before you start

- A recent iPhone (iOS 15 or later, any model with ARKit: iPhone 6s and newer) and an [ARCore-supported Android phone](https://developers.google.com/ar/devices) on Android 7 or later.
- A release or profile build. On Android the AR plugin's own notes say tracking is poor in debuggable builds:

  ```bash
  flutter run --release --dart-define-from-file=env/prod.json
  ```

- A user account with at least two assigned, published models:
  - one **small** model, under about 50 MB;
  - one of your **real** exports.
- A well-lit room with a textured floor (not a plain glossy one) and a table.
- About 3 × 3 m of clear floor for life-size mode. Somewhere larger, ideally outdoors, for a whole house.

## Model size: read this first

Both the 3D view and AR load the entire GLB into memory and then decode every mesh and texture.

Tested with a real Unreal Engine 5.8 export (`Lvl_FirstPerson.glb`: 1.08 GB, about 11 million triangles, 950 textures, a house on a 60 × 49 m plot):

| Step | Result |
|---|---|
| Chunked upload in the dashboard (129 chunks) | Worked. Stored SHA-256 identical to the source file |
| Queue processing | Worked, worker memory about 76 MB |
| Download in the app, with a pause and resume | Worked. File on the device identical to the source |
| 3D view, iOS Simulator | **The app was killed** (native abort at 2.6 GB of memory). Not catchable |
| AR | Not attempted: it would fail the same way |

Because of this, **the server now makes a phone-sized copy of every upload over 20 MB** (glTF Transform, run by the queue). For this export: 69 seconds, 145 MB, 1.75 million triangles, textures capped at 256 px. The app downloads that copy; the original is kept. The copy opened in the 3D view on the Simulator using 600 to 950 MB of memory and rendered correctly.

The app still refuses, with an explanation, anything that would crash it:

| Limit | Value | Where |
|---|---|---|
| 3D view asks first | over 300 MB | `ModelLimits.viewerWarnBytes` |
| 3D view refuses | over 600 MB | `ModelLimits.viewerMaxBytes` |
| AR refuses | over 200 MB, or over 2 million triangles | `ModelLimits.arMaxBytes`, `arMaxTriangles` |

These limits apply to the file the phone receives, which is normally the optimised copy. They are conservative guesses from one model on a simulator. **Part of device testing is finding the real limits for your phones**, then adjusting `mobile/lib/features/viewer/domain/model_limits.dart` and, for quality against size, `backend/config/optimizer.php` (`OPTIMIZER_TEXTURE_SIZE`, `OPTIMIZER_SIMPLIFY_RATIO`, `OPTIMIZER_SIMPLIFY_ERROR`). After changing those, use "Optimise again" on a model in the dashboard.

Things to judge on a real phone for each optimised model:

- [ ] Is 256 px texture detail acceptable up close in life-size AR? If not, try 512 and watch memory.
- [ ] Are thin or small parts (railings, window frames, furniture) still intact after simplification?
- [ ] Does the phone stay responsive, and how long does the model take to appear?

## Checklist

Do every section on **both** the iPhone and the Android phone. Record the device model and OS version with the results.

### 1. Sign in and list

- [ ] Sign in with the test user. The model list shows only that user's models.
- [ ] Wrong password shows a clear message.
- [ ] Turn on airplane mode, reopen the app: the list still shows, with an offline notice.

### 2. Download

- [ ] The model's size is shown before downloading.
- [ ] On mobile data (Wi-Fi off), starting a download asks first.
- [ ] Progress shows percent, speed and time left.
- [ ] Pause, wait ten seconds, resume: it continues from where it stopped.
- [ ] Start a large download, switch to another app for a minute, come back: it has kept going or finished.
- [ ] Start a large download, turn on airplane mode for 20 seconds, turn it off: the download recovers.
- [ ] **Android:** a download notification with progress appears. (Allow notifications when asked.)
- [ ] After completion the model shows "Downloaded" and opens with no connection.
- [ ] Pause a download, wait more than two hours, resume: it starts again from zero by itself and finishes, without an error. (The link had expired; see known limitations.)
- [ ] "Remove" frees the space. Settings shows the total and "Clear downloaded models" empties it.
- [ ] Sign out and sign in as a different user: none of the first user's downloads remain.

### 3. 3D view

- [ ] The small model opens framed in the middle of the screen, lit, with correct colours.
- [ ] One finger turns the model, pinch zooms, two fingers slide it. **Pinch in all the way:** you can get to about a metre from a wall or a window, far closer than before.
- [ ] The + and − buttons zoom in steps.
- [ ] Double-tap a window or the front door: the view glides to it and comes closer, with that spot in the middle. Double-tap empty background: it only zooms.
- [ ] "Front", "Right", "Back", "Left" and "From above" show those sides. Check that "Front" really is the front of your homes; it assumes the export faces the usual way. "Reset" returns to the opening view.
- [ ] Zoom and drag feel smooth on the real phone with your real model, not only on the small one.

**Walk inside**

The model needs a walk map for walls and stairs to work. New uploads get one automatically; for a model uploaded earlier, press "Optimise again" in the dashboard (or run `php artisan models:walk-maps` on the server) and download it again in the app.

- [ ] From the opening view, tap "Walk inside": you are standing inside the home on the ground floor, at eye level, facing into a room. Not on the roof, not in the basement, not nose to a wall.
- [ ] Push the stick a little: you walk. Push it all the way: you run. Release: you glide to a stop within a step, without a jerk.
- [ ] Drag anywhere else on the screen to look around, including up and down. Rooms look wider than in "Look around" (a wider lens is used indoors).
- [ ] **Walk into a wall:** you stop just short of it. Walk into it at an angle: you slide along it.
- [ ] **Walk into a sofa, a bed, a kitchen island:** you stop. You do not climb onto them.
- [ ] **Walk up a staircase** by pushing the stick: you climb it and arrive on the upper floor. Walk back down.
- [ ] Walk to the edge of a balcony or a stair landing without a railing: you stop at the edge.
- [ ] Walk out of a door onto a terrace and step down onto the lawn if the step is small.
- [ ] **Doors:** note any doorway you cannot get through because the door is modelled shut. See known limitations.
- [ ] Standing right at a window, the glass is invisible, so it looks as if you are outside. Turn around to check. Note whether this confuses you.
- [ ] **Tap the floor** a few metres away: you walk there. Tap a wall or a sofa: you walk up to it and stop.
- [ ] The up and down arrows take you to the floor above or below where you stand, when there is one.
- [ ] The slider button opens walking settings: turning speed, "Drag up to look down", and "Turn the phone to look around".
- [ ] **Turn the phone to look around** (hold it upright): turning left looks left, tilting up looks up. If either is reversed on your phone, report which. This has never run on a real phone.
- [ ] After two minutes of walking with your real model: is it smooth? Is the phone hot?
- [ ] "Look around" takes you back outside, looking at where you were.
- [ ] In "Look around", double-tap a spot on an upper floor or a terrace, then tap "Walk inside": you stand on that spot.
- [ ] With a model that has no walk map: walking still works, passing through walls, at one height changed by the arrows.

**HD version**

Needs a server with the HD update, a model over 20 MB, and a phone with 6 GB of memory or more (the button is hidden on smaller phones).

- [ ] After downloading a model, "Get HD version (… MB)" appears under "View in 3D". On a phone with less than 6 GB of memory it does not.
- [ ] Tap it: a percentage counts up. Keep the app open; it finishes with "HD version on this device".
- [ ] Open the 3D view and walk inside: **surfaces are visibly sharper** than before (wood grain, fabric, tiles). Compare with a second phone on the standard version if you can.
- [ ] **This is the important one:** walk around for two minutes. Does the app stay open, and stay smooth? Note the phone model. I could not measure real memory use: the simulator does not keep these textures compressed, a phone should.
- [ ] AR still opens (it uses the standard version).
- [ ] "Remove HD" frees the space and the 3D view goes back to the standard version.
- [ ] Start the HD download and leave the app: it stops. Coming back, the button is there again and starts from the beginning (see known limitations).

### 4. Camera permission

- [ ] First time opening an AR mode: the system asks for the camera, with the text "The camera is used to show your home models in augmented reality…".
- [ ] Choose **Don't Allow / Deny**: the app explains why it needs the camera and offers to ask again or open Settings. It does not crash or show a black screen.
- [ ] **Android:** deny twice ("Don't ask again"): the app offers "Open Settings".
- [ ] Turn the camera on in Settings and return to the app: AR starts without restarting the app.
- [ ] The 3D view works the whole time, with or without camera permission.

### 5. AR tabletop

- [ ] Open "AR tabletop". The camera image appears.
- [ ] **Android:** the hint asks you to move the phone. Moving it slowly over a table, dots or a grid appear on the surface, and the hint changes to "Tap a table or the floor…".
- [ ] **iPhone:** the hint says "Tap a table or the floor…" from the start (the AR plugin does not report tracking quality on iOS). Dots still appear on surfaces as you move the phone.
- [ ] Tap the surface: after a moment the model appears **on the table**, about 40 cm wide, sitting on the surface rather than floating or sunk into it.
- [ ] The model is centred on where you tapped, not offset to one side.
- [ ] The scale label reads something sensible, for example "Scale 1:50" for a 20 m house.
- [ ] **Walk all the way around the table.** The model stays fixed to the table and you see every side.
- [ ] Lean in close: detail holds up, the model does not jitter badly.
- [ ] Colours look natural, not washed out or far too bright. Unreal exports contain the level's lamps; if a model that looks right in the 3D view is almost white in AR, the AR renderer is using them. Report it: the fix is to strip lights from the phone copy on the server.
- [ ] Pinch: the model grows and shrinks, and the scale label follows.
- [ ] Twist with two fingers: the model turns about its centre.
- [ ] "Reset" returns it to the starting size and angle.
- [ ] "Reposition" removes it; tapping a different spot places it there, at the size you had chosen.
- [ ] Cover the camera with your hand for five seconds, then uncover: tracking recovers and the model is still where it was.
- [ ] Press back: the camera stops (the green/orange camera indicator goes out).

### 6. AR life-size

Stand where you have room.

- [ ] Open "AR life-size". Scan the **floor**.
- [ ] Tap the floor: the model appears at full size. The label reads "Life size 1:1".
- [ ] **Check the scale with a tape measure.** Pick something of known size in the model (a standard interior door is about 2.0 m tall and 0.8 m wide) and compare it with a real door or a tape. If it is 100 times too large or small, the export's units are wrong (centimetres instead of metres): fix it in the Unreal export settings, and put a note in the model's "Real-world scale note" in the dashboard.
- [ ] The model's floor sits on the real floor.
- [ ] **Walk into the model.** Walls and rooms stay in place around you as you move.
- [ ] Walk 5 m in a straight line and back: note how far the model drifted.
- [ ] Twist with two fingers: the model turns. Pinch does nothing (life-size is fixed at 1:1).
- [ ] "Reposition" and "Reset" work as in tabletop mode.
- [ ] After two minutes of walking: is the phone hot, is the frame rate still acceptable?

### 7. Failure handling

- [ ] Upload a large export in the dashboard: it shows "Optimising for phones", then "Optimised for phones" with both sizes. The app lists the smaller size.
- [ ] With a model that is within the limits but still too heavy for the phone (if you find one): the app shows "The model could not be shown in AR" with "Try again" and "Back", and no raw technical message appears at the bottom of the screen.
- [ ] Open AR with a model over the AR limit: the app says "Too detailed for AR" and stays open.
- [ ] Open the 3D view with a model over 600 MB: the app says "Too large to display" and stays open.
- [ ] Lock the phone during AR and unlock it: the app resumes or recovers; it does not show a frozen image forever.
- [ ] Take a phone call or open the camera app during AR, then return.
- [ ] In the dashboard, unassign a model the phone has downloaded; pull to refresh in the app: the model disappears and its file is deleted.
- [ ] In the dashboard, deactivate the user; do anything in the app: it signs out and says why.

### 8. Devices without AR

- [ ] On a phone or emulator without ARCore/ARKit: the two AR buttons are not shown at all, and "View in 3D" works.

## Known limitations to keep in mind while testing

- **iOS mis-scaling risk.** The AR plugin sets the scale of each top-level object in the model to one fixed value when it loads on iOS. A model whose top-level objects carry their own scale (the real export tested has many) may come out with parts at the wrong size on iPhone only. If the model looks correct in the 3D view but broken in AR on iOS, this is the cause, and the fix is to bake transforms in the export or replace the plugin.
- **The AR plugin is a small project** with one main maintainer. All AR code that touches it is in one file, `mobile/lib/features/viewer/data/ar_flutter_plugin_viewer_service.dart`, behind the `ArViewerService` interface.
- **Two copies of the Filament engine** ship on Android (one inside the 3D viewer, one inside the AR plugin). They compile together; whether they coexist at runtime has not been tested.
- **Android out-of-memory is fatal.** The AR plugin reads the file into the Java heap, which is far smaller than the phone's total memory. An oversized model closes the app; the size limits above exist to prevent that.
- **The HD download is simple on purpose.** It runs only while the app is open and restarts from zero if interrupted, unlike the main download. At about 150 MB on Wi-Fi that is a minute or two.
- **HD memory use on real phones is unmeasured.** On the simulator the HD copy used about 0.5 GB more than the standard one, because the simulator unpacks the textures. Phones keep them compressed and should need about the same as now, but nobody has measured it. A 1024 px HD copy (`HD_TEXTURE_SIZE=1024` on the server) made a file of only 164 MB but crashed the simulator's graphics driver; try it on a real phone before relying on it.
- **Doors modelled shut block the way.** The walk map treats a closed door as a wall. Objects whose name contains "door" are left out of the map so you can pass (`WALK_MAP_SKIP` on the server), but the export tested names its objects differently (`Rectangle…`, `Box311`), so that did nothing for it. Either export with doors open or tell me how doors are named in your exports.
- **The walk map is coarse on purpose** (10 cm grid). A doorway narrower than about 70 cm may feel tight; obstacles between 30 and 40 cm tall can be walked through.
- **Glass is solid and invisible.** You are stopped by windows, as you should be, but nothing shows that glass is there.
- **"Front" is an assumption.** The side buttons assume the home's front faces the standard forward direction of the file. It is right for the export tested. If your exports face another way, the labels will be wrong until a per-model setting is added.
- **Expired download links.** A download paused for longer than the link's lifetime (2 hours) gets a new link automatically, but restarts from zero: the download plugin cannot continue a partial file from a new address. Raise `API_DOWNLOAD_URL_TTL` on the server if this happens in practice.
- **AR errors are caught indirectly.** The AR plugin reports a model that failed to load only by showing its own on-screen message. The app intercepts that message and shows its own screen instead. This is covered by tests but has never run against the real plugin on a device.
- **First launch on Android.** Whether the phone supports AR is asked once per app run. If Google Play has not answered after about 11 seconds (first launch, no network), the AR buttons stay hidden until the app is restarted.
- **Embedded lights.** The dashboard preview ignores light sources saved in the file (Unreal lamps made it almost white). The app's 3D view showed the same file correctly. AR on a device is unknown; see the tabletop checklist.

## Reporting results

For anything that fails, note: device and OS version, the model's name and size, which checklist line, what you saw, and a screen recording if possible. For crashes on iOS, the crash log is in Settings → Privacy & Security → Analytics & Improvements → Analytics Data, under the app's name.

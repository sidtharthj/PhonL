# PhonL: summary

Last updated: 30 Dec 2026. Version 2.9.2.

## Where things are

- The app is in `app/`. The app was called SoundLounge up to version 2.4. Version 1.x was another program, which stays in the git history up to `3ab709c`.
- Installers land in `packaging/out/` (not in git). The Mac app is built by GitHub: `.github/workflows/mac.yml`.
- Product idea and rules: `docs/PRODUCT.md`. Where another document says something else, that one counts. Design: `docs/DESIGN.md`.

## Decided, not built yet

`docs/PRODUCT.md` changed on 29 December 2026. These parts of it, and what was decided along with it, are still to do:

- **Downloads on the Mac.** The app's own downloader is gone, because YouTube refused it nearly every time, and yt-dlp is not on the Mac yet.
  The system's sandbox keeps the app from starting a program from outside. The idea: put `yt-dlp_macos` into the app when GitHub builds it.
  Until then the Mac app shows no downloads.

## New in 2.9.2

There was no 2.9.1.

- **Vibration has a page of its own** in the settings, in place of the switch (`VibrationScreen`, `FeelPart`): a strength for the wheel, 40% at
  first, and one for the buttons, 60%, both weaker than in 2.9.0. It works like the sound page, and both are now one list (`LevelList`). 0% is
  off, and who had the switch off starts there. They are kept as `level_feel_wheel` and `level_feel_press`, so phones share them and backups
  take them along.
  - `MainActivity.buzz`: a phone that has a click of its own plays that one weaker (`PRIMITIVE_CLICK`, from Android 11). Others get a plain buzz
    of that strength, and those that know only on and off get a shorter one.
- **The search for similar songs does not give up as long as the song plays** (`SimilarQueue`). When YouTube turns it away it is tried again after
  30 seconds, then after 1, 2 and 5 minutes, before it was always 5, and once more 15 seconds before the last song ends, whatever the wait
  (`_lastCall`). Meanwhile the players say that they are looking. Google turns requests away with a 403 and a page about automated queries; seen on
  30 Dec 2026 behind Cloudflare WARP, for a few requests of many.
- **Only when that last call fails do songs follow that the user has already** (`_fallBack`, `_ownLike`), two at a time, and YouTube is asked
  further. They come from the liked songs, the mixtapes, the user's files and Recent, and go with the song when they are by the same artist, or by one
  that YouTube played along with it before (`performers` in `lib/bring/match.dart`); without a connection only those on the device. If none fits, the
  players say why nothing follows and point to the search (`SimilarQueue.trouble`). It is still tried a few times after the last song is over, which
  it was not: a song shorter than the wait was the end of the music.
- **Covers fill their place on the pocket player.** YouTube sends every cover as 4 to 3 and puts black bars above and below a video or an album, which
  left a gap beside it. `coverShape` tells the two apart by the plain color beside an album's cover, `ArtStore` leaves the bars out, and a video's
  cover is shown wide (`DitheredArt.wide`). Where a square cover leaves room beside it, the number and where the song is from are laid out wide.
- **A line with Japanese in it is no higher than others** on the stereo; "Songs like" and such a title overflowed by a pixel.
- **A new logo:** the click wheel in Tuxedo's colors on a black square with round corners. `make_icon.py` now writes every size straight to where
  Windows, the Mac and Android look for it, also for the tray (`assets/tray.png`) and the menu bar (`assets/tray_mac.png`).

## New in 2.9.0

What was begun as 2.8.1 is in here too; there was no release of that name.

- **A press on a song opens its menu**, by touch, by the centre button and on the stereo, so that it never interrupts what plays. Play is the
  first row, so two presses play it (`trackRow`, `SongOptions.play`). Where a song is being chosen for a mixtape or an import, a press still
  chooses it.
- **Two small keys on the pocket player**, in the corners beside the wheel: options on the left, back on the right, which goes home when held
  (`lib/device/side_key.dart`). The dots and the Back row on the screen stay.
- **A song from the search, or from a link to one song, is followed by songs like it** (`lib/audio/similar_queue.dart`), some by the same artist
  and others that go with it. The song starts at once; the rest arrives a second or two later, and more is fetched when two are left. Lists and
  mixtapes still play in their own order. On repeat the queue goes round with what it has. The list is YouTube Music's radio for that song, and
  YouTube's own mix when that has nothing (`YouTubeSource.related`, `lib/source/song_radio.dart`). The page Similar songs is gone.
- **Add to queue** puts a song after those already added and before the rest of the queue, also with shuffle (`_Entry.added`).
- `tool/similar_check.dart` tries all this in the real app.
- **Downloaded songs keep their cover** as a `.jpg` beside the sound (`Downloads.coverOf`), for the screen (`ArtStore.kept`) and for Android's
  notification. Songs from before get theirs at the next start with a connection.
- **A small sign before the artist** marks a song that is on this device (`Glyph.kept`, `WheelRow.mark`, `keptMark`). An artist's name that is too
  long now travels like a long title, and the sign stays (`MarkedLine`).
- **An import looks among the recordings YouTube Music knows first** (`MusicSource.recordings`). YouTube's own search left out the studio
  version of some songs, and a concert took its place. "Tour" and "concert" in a title now count as live. When YouTube Music cannot be read,
  the usual search does it alone. `flutter test tool/match_check.dart --dart-define=SET=concerts` tries it for real.
- **Tuxedo is the theme to begin with** (`Skin.usual`), also for those who never chose one. Field blue was it before.
- **Seven themes**, 13 in all: Pearl, Espresso and Pine of one tone; Bumblebee and Flamingo of two; Dusk and Slate dark, but not black.
  **Six more label colors**, 12 in all. An older PhonL shows the new ones as Chalk.
- **Android: vibration and the wheel's sound** go through `MainActivity.kt` (`AndroidFeel`, channel `phonl/feel`). Flutter's own buzz follows the
  phone's setting for touches. This one counts as media and has its own place in the settings. The wheel has louder, longer takes for phones
  (`wheel_phone_*.wav`) and a `SoundPool`, as a music player was too slow for it.
- **Gone:** the About page, and the YouTube account page with everything behind it. Signing in is for the sync (Google) and for importing
  playlists (Google and Spotify). YouTube's own player is always a guest. A sign-in left from before is ended once, at the first start.

## New in 2.8.0

- **Only the sound of a YouTube song is fetched, and PhonL's own player plays it** (`lib/data/songs_ahead.dart`, `DevicePlayer._awaitSound`).
  yt-dlp brings it as a file into the app's cache; the next song is fetched while one plays, so that it follows at once. The newest 60 files are
  kept, out of sight, and a download takes them over instead of fetching again. It goes on when the user leaves the app.
  - The sound is Opus of about 60 kbit/s, some 1.6 MB for a song of 3:30. "Sound from YouTube" in the settings changes that to about 130 kbit/s
    and 3.4 MB (`betterSound`). YouTube packs Opus into WebM, which the players here do not all open, so `lib/source/webm_opus.dart` moves it
    into an Ogg file without touching the sound.
  - The cover is shown. "Video" in a song's options, or "Video in place of the cover" in the settings, shows the picture on Now playing
    (`showVideo`). YouTube's embedded player then plays the song, and nothing is fetched beside it.
  - YouTube's player also steps in, behind the screen (`StageView.hiddenAt`), when the sound is refused, does not come within 45 seconds or does
    not play, and always on the Mac. After a refusal no sound is fetched for 15 minutes.
  - Android stops that player when the user leaves. The app then goes on with the sound alone, or starts the player again when the sound is not
    to be had (`DevicePlayer._goOnAlone`). For this, `StillSeen` in `MainActivity.kt` tells the web view that it is still in view.
  - `tool/background_play_check.dart` tries all this for real.
- **Downloads.** A song's options, a mixtape and every list from a link offer Download; My files > Downloads shows what is here and what is
  coming. A downloaded song plays from its file, so it needs no connection, and goes on in the background.
  - Download brings the sound only. "Download with video", below it, brings the picture as well, as a silent file of its own (H.264, at most 720p,
    about 26 MB for 3:30). `lib/youtube/file_picture.dart` keeps it in step with the sound. `film.dart` shows it with Flutter's video package, and
    on Windows with the web view, because the package for Windows failed on these files.
  - `lib/source/yt_dlp.dart` gets the sound with yt-dlp and without an account. On Windows the app fetches `yt-dlp.exe` from its makers' page on GitHub when it first starts, compares it with their checksum, keeps it in `tools`
    in its folder and looks for a newer one every two weeks. In the Android app it is built in (`youtubedl-android`, GPL-3.0), and that package
    renews it over HTTPS, without comparing a checksum; `proguard-rules.pro` keeps what it looks up by name. After a refusal the newest yt-dlp is fetched and tried once.
  - `lib/data/downloads.dart` fetches one song at a time and keeps them in `downloads` in the app's folder. The row is
    remembered when the app closes (`waiting.json`). Neither sync nor backups take downloads along.
  - `PlayerSnapshot.inYouTube` tells whether the current song needs YouTube's player. Being a YouTube song is not enough any more.
  - `tool/download_check.dart` downloads a real song, and `tool/download_play_check.dart` also plays it in the real app.
- **When YouTube refuses.** PhonL does not get past the robot check. It waits until YouTube answers again.
  - Downloads: after a refusal the whole row waits 5 minutes, then 15, 30, 60, 120 and 240 while it goes on being refused; without a
    connection 1, 2, 5 and 10 minutes. Then it goes on by itself, also after a restart. "Try now" on the Downloads page ends the break. The
    refused song goes last, and counts as failed after six refusals. There are 4 seconds between two songs.
  - A song whose upload is gone, or may not play here, is replaced by another upload of it (`lib/bring/other_uploads.dart`), for downloads and
    for playing. Only one the import would call sure counts, so no covers or live versions; three uploads at most. The song keeps its name and
    place, the app says so, and Credit names whose upload is heard (`PlayerSnapshot.standIn`, `Downloads.from`).
  - A song that breaks off in YouTube's player is opened once more after 3 seconds, where it was. A refusal there is not asked about again.
- **Spotify by link** (`spotify_link.dart`): a public playlist, album or song, without a sign-in, from Spotify's page for embedding. It shows the
  first 100 songs of a playlist. For a longer one the app offers to sign in, which brings all of it when the playlist is the user's own;
  Spotify gives nobody else the whole list. Pasted under Bring in a playlist, From a link, or in the search.
- The repository has to be public for updates in the app: installed copies ask GitHub without signing in. It was private for part of 29 Dec 2026.

## New in 2.7.5

- **YouTube playlists open by their link again.** YouTube describes the songs on a playlist's page in a new way (`lockupViewModel`), which
  `youtube_explode_dart` 3.1.0 does not know, so every playlist looked empty. The app now reads these pages itself, the old way and the new
  (`lib/source/playlist_page.dart`). A private playlist and a mix say what to do. `tool/playlist_check.dart` tries real ones.
- The address of a song that plays from a playlist brings in the whole playlist.
- **Spotify for other people.** A key of the Personal tier lets in its owner's account and five more. The Business tier, which has no such limit,
  is for registered businesses only (December 2026). So an account that is not let in is shown the way without signing in, by a CSV file.
  Letting every user enter a key of their own was turned down: Spotify's policy allows one key per app.

## New in 2.7.4

- **The right recording** (`match.dart`, `finder.dart`): the first real import from Spotify brought covers, because a cover that names the
  band in its title counted as the band's. Now it matters whose upload it is: the artist's channel, a label's ("Provided to YouTube by",
  whose names are read from the search result, `Track.credits`), somebody's, or another singer's. More marks of covers are known, also Japanese
  and Korean. Somebody's upload is only sure when nothing else is in its title and the length fits to 3 seconds.
- Spotify and some tables tell the number of the recording (ISRC). It is searched for first, and brings the label's own upload of that very
  recording. Without one, a doubtful song gets a second search with "topic" added.
- **Two sides, by choice** (`ChooseSides` in `mixtapes.dart`): whatever makes a mixtape of several songs asks first: all on side A, half on
  each, or from which song on side B starts. `createMixtape` takes the two sides and no longer divides anything itself.

## New in 2.7.3

- **Uninstall PhonL**, at the bottom of Settings (`lib/update/uninstall.dart`, `lib/screens/uninstall.dart`): the app, its data folders and
  sign-ins, and the copy in Google Drive unless the user keeps it. The files there are deleted, the folder goes to Drive's bin, because
  the user may have put something in it. Windows: the uninstaller with `/ALL=1`; without it, from Windows' settings, the library stays.
  Android: the system asks and does the rest. Mac: the app empties its own folders, and Finder shows it for the user to drag to the
  Trash, because the sandbox does not let it do that itself. macOS sometimes leaves an empty preferences file behind.
- Builds have a Spotify key, so the import of Spotify playlists is there for the first time: Mixtapes, Bring in a playlist.
- **A Spotify of our own** (`app/test/bring/fake_spotify.dart`): a small web server as strict as Spotify's guide of December 2026. The tests and
  `player_check.dart` go the whole way against it, from the sign-in in the browser to the finished mixtape. It found two faults, both fixed:
  the app went on asking when its longer allowance was used up, and offered shared playlists that Spotify does not open for the user.

- **Closing on a Mac**: a second request to close, such as when the menu bar icon goes, ended the app while it was still writing. Now it is
  asked only once (`AppDelegate.swift`), and uninstalling clears everything before it asks at all.

## New in 2.7.2

- **Typing on Google's page inside the app** (Android, YouTube sign-in): Android gives the app each key before the page, so Backspace went back
  and ended the sign-in, and Space played. While that page is open, all keys but Escape are now the page's (`DevicePage.isWebPage`).
- Going back during any sign-in asks once more first (`LeaveGuard`).
- Google sync is the first row of the settings, with Sync now under it once signed in, and is also on the YouTube account page.
- 2.7.1 was never released; its change is part of this version.

## New in 2.7.1

- The sync keeps its files in a visible folder, PhonL, with the permission `drive.file`. Google's guide allows the hidden folder for apps
  (`drive.appdata`) for a sign-in with a code, but its server refuses it: found with the first real key. The pretend Google in the tests
  refuses it now as well. Files are found wherever they are in the Drive, and are made again when somebody deletes them.

## New in 2.7

- **Google sync** (`lib/sync/`, page in `lib/screens/sync.dart`), in builds with keys: mixtapes, likes, recent songs, past searches and
  settings are the same on every device that is signed in. Volume, queue, window and the YouTube sign-in stay on each device;
  sound levels are shared among phones and among computers.
- Each device writes one file of its own into the user's Drive and reads those of the others, because Drive
  cannot refuse a write that would overwrite somebody else's. `shared_state.dart` merges them: every like, song and mixtape carries the
  time it was last added or taken away, and the later one counts. Whatever order the files are read in, all devices end up the same.
- A device that joins, or whose library was damaged, only adds: what is missing there was never deleted by anybody.
- It syncs at the start, 8 seconds after a change, every 5 minutes, and before closing. Times of changes are noted at once, also offline.
- The sign-in is kept in `sync/pass` beside the library, on Windows locked to the Windows account (`pass_store.dart`).
- Signing out of the playlists no longer ends the sign-in at Google, as that would end the sync everywhere.
- **Windows plays files with its own build of mpv 0.42 and FFmpeg 9.1** instead of one from 2023: `packaging/decoder/`, `app/windows/mpv/`.
  Windows' own player was tried first and turned down: it showed wrong lengths and hung on a damaged file.
- On a Mac the player is told to be exact about lengths. Left to guess, it was off by almost two seconds in a minute of OGG.
- `app/tool/player_check.dart` now plays every kind of file, an odd name, a damaged file, and syncs two libraries over a pretend Google.
  GitHub runs it on a Mac with every push and on an Android emulator when asked (`android.yml`).
- The Mac run used to call itself a success although a check had failed: its test for that never stopped it. Now it does.

## New in 2.6

- **Bringing in playlists** (`lib/bring/`, pages in `lib/screens/bring.dart`), under Mixtapes. Files: Google Takeout, Spotify's data, CSV,
  M3U, text, also zipped (`list_files.dart`). Typed or pasted songs. The user's own playlists after a sign-in, in builds with keys.
- **Finding the songs** (`finder.dart`, `match.dart`). One after the other, and a doubtful one is shown as such. Without an account the app
  searches YouTube's site every 7 seconds: at one every 3 seconds YouTube asked for a robot check after five songs. Such a check is a
  refusal: the app stops, says so, and goes on only when the user says so. The list is kept in `bringing.json` until it is saved or dropped.
- **The official way** (`google_lists.dart`): signed in with Google, songs are searched with the YouTube Data API, 100 a day per project,
  and videos that are known by their id come 50 at a time. Google's sign-in for small devices: a code typed on Google's page.
- **Spotify** (`spotify_lists.dart`) only reads the user's own playlists. Its rules allow people to take their own playlists elsewhere.
- Neither sign-in is written to disk. The keys are not in the repository: `docs/KEYS.md`.
- YouTube's check for robots used to be reported as a missing connection. Now it is recognised and not followed.
- Playlist links bring up to 1000 songs, before 200. A YouTube song without a length gets it when it is played.

## New in 2.5

- **The app is called PhonL**, with a logo of its own: a slender player with P and L on its screen, up to 2.9.0.
  Some names stay on purpose, because the systems find the library or the app by them: `com.soundlounge.soundlounge` (Android and Mac),
  the setup's `AppId`, `SLP` in front of mixtape codes, and `soundlounge` inside backups.
- On Windows the library moves from `%APPDATA%\SoundLounge` to `%APPDATA%\PhonL` at the first start (`lib/data/app_folder.dart`), and the
  setup runs the old app's uninstaller, which leaves the library alone.
- **Mixtapes are the only playlists.** A `Mixtape` is a playlist with two sides and no limit on songs or minutes. When a side is over
  the deck turns the tape and the other side plays (`Player.onward`); repeat covers both sides. Shuffle is set once for the whole mixtape
  and mixes each side by itself: the songs of the two never mingle.
- **Playlists from before** become mixtapes at the first start, half of the songs on each side. `playlists.json` is kept beside the
  library under another name. Old backups and mixtape codes are still read. New codes are version 2, which 2.4 politely refuses,
  and so are new backups.
- A list rescued from its spare copy used to be written back empty, and was gone at the start after. Fixed, with tests.
- **Updates in the app** (`lib/update/`). It asks GitHub for the newest release after the start and once a day, says so once, and
  **Settings > Updates** fetches, checks and installs it. Windows: the setup waits for the app to close, replaces it and opens it again.
  Android: the system asks. Mac: the sandboxed app may not replace itself, so it opens the disk image and the user drags the app over.
  Only release builds look. Every release needs its three files, named as before, or that system finds no update.
- **Sounds** for the wheel, the knobs, the stereo's keys and presses (`app/assets/make_presses.py`), each with a level in
  **Settings > Sound volume**, where a level of 0 is off; there are no other switches. On at first on computers, off on
  phones. The loudest level is half of what the files hold (`SoundPart.loudness`). Windows plays several at once (`windows_voices.dart`).
- Putting a tape in and turning it over sound like a real deck: separate touches of plastic, measured from a recording and rebuilt.
- A tape fills its holder in every window size. In 2.4 it was drawn too small at most of them, and sat in a corner.
- The stereo's right-hand knob is called Scroll. Keys, knob names and MENU are printed in Righteous, with its letters set apart.

## New in 2.4

- **The cassette deck** (`lib/screens/deck.dart`, drawn by `deck_view.dart`). Playing a tape puts it in the deck: it slides in, the door
  shuts, the reels wind while it plays. Side swap and rewind are on Now playing, on the stereo beside the deck, and next to a video.
  With repeat on, the player waits while the tape rewinds.
- The deck's sounds are made by `app/assets/make_tape.py`; nothing is recorded. **Settings > Sound volume > Tape deck** sets them.
- YouTube's picture makes way for the deck while the tape is handled and once a side has ended. Nothing plays then.
- **Search while typing:** five songs, 0.45 s after the last letter. After YouTube refuses one, it waits until the user presses Enter.
- **Back** is in the title strip of every page and the last row of every list. Choosing something no longer leaves the page.
- Stereo: the station and the pages each have a screen of their own; picture and next songs share one.
- The tape's color covers the whole label. The themes Black and silver and Blue and white are now Tuxedo and Sailor.
- The smallest window is 250x336, so that the player starts within a quarter of a 1024x768 screen as well.
- Gradle 9.9.4, Android plugin 9.5.3, Kotlin 2.5.0, and newer steps for GitHub's build.

## New in 2.3

- **The stereo.** Filling the screen of a computer, the pocket player becomes a hi-fi receiver: tuning dial, two knobs, keys for
  every page, the queue in view, and the picture always top right. F11 or the middle window button switches; it always starts small.
- Two new colors, now called Tuxedo and Sailor. + and - change the volume.
- **Security round**, described in `SECURITY.md`: signing out is checked, backups hold no file paths, files that are really
  lists of addresses are refused, addresses in tapes and backups are rebuilt, tighter rules for the web view, Android, the
  installer, the Windows program itself and GitHub's build.

## New in 2.2

- YouTube is the only online source. Spotify, Audius, the Internet Archive and all downloading are gone.
- **YouTube account** on the home screen: sign in, sign out, or stay a guest.
- Android: the sign-in now reaches YouTube's player. Before, the system kept its cookies from it.
- Windows and Mac: the window opens within a quarter of the screen. The size 2.1 remembered is ignored once.
  The smallest size is 260x400, because YouTube's picture needs 200x200 pixels.
- In a small window the wheel gives up some room only while a YouTube picture shows; the title moves to the top line.
- Windows: signing in opens a browser window of its own, which shares its sign-in with the player. The user's normal
  browser cannot do that. On the Mac the page is in the app, whose window is larger meanwhile. On Android it fills the screen.
- A YouTube song that stopped because its picture was hidden goes on when the picture is back.
- Songs from removed services are left out of the library. The original files are kept beside it as `.corrupt-...`.

## How it fits together

- `lib/audio/device_player.dart` owns the queue. `routing_engine.dart` sends a song to the local engine or the YouTube player.
- `lib/youtube/`: the official IFrame player in a web view, for the video and as a second way to the sound, and the videos of downloaded songs.
- `lib/stereo/`: the full-screen face. `lib/screens/device_app.dart` chooses between it and `lib/device/device_shell.dart`.
- `lib/desktop/`: window and tray. `lib/sync/` and `lib/bring/`: the sync and the playlists, the only parts with a sign-in.

## Good to know about YouTube

- Songs play from a file in PhonL's own player, also in the background. YouTube's player is there for the video, and for when the sound cannot
  be fetched.
- That player shows YouTube's adverts, and is always a guest.
- The user's own files also play in the background, on Windows and Mac from the tray or menu bar.

## Decisions

- YouTube songs are to play in the app, and everything can be downloaded (29 December 2026). Before, YouTube songs were never to be
  downloaded or their sound extracted.
- YouTube stays the only online source. The user's own files stay too, because they are no online source. They also play in the background.
- The Mac app keeps the system's sandbox.

## Open points

- Two real songs in a row there from their sound alone have not been seen yet, as YouTube refused the second each time.
- YouTube may still refuse a download with its robot check; the wait after that is a guess.
- The Spotify sign-in for a long playlist was not tried in the app yet.
- Windows: a web page inside the app was blank in a few of many starts. Songs did not show it.
- The two sign-ins for playlists were only tried against stand-ins. They need the owner's keys, see `docs/KEYS.md`.
- YouTube Music's private library songs and Watch later cannot be read through Google's interface.
- Widescreen videos have black bars in a small window: YouTube's player may not be less than 200 pixels high.
- The web version waits, as decided in December 2026.

## Checked

- 2.9.2, 30 Dec 2026: 1005 automated tests pass. The real app on Windows (`tool/similar_check.dart`): YouTube turned the first request for similar
  songs away, the player went on looking and had 49 new ones after 30 seconds, none of them from the liked songs. On the Android emulator the
  update from 2.9.0 keeps what was there, and the vibrator gets 40% from the wheel and 60% from a press. On GitHub's Mac the released
  disk image is found and opened by an older version, and uninstalling leaves nothing behind. A YouTube song has not been heard on a Mac yet.
- 2.9.0, 30 Dec 2026: 955 automated tests pass here and on GitHub. Four songs that used to come in as concert versions are found as the studio
  recording on the real YouTube (`tool/match_check.dart`, `SET=concerts`).
- 2.9.0 on the Android emulator, the released APK: it takes the place of 2.8.0; the vibrator gets a click for the wheel and a stronger one for a
  press; a song from the search plays after about 18 seconds, goes on after leaving the app, and a similar one follows it. On the owner's phone
  everything worked, and the vibration was a little strong.
- 2.9.0 on Windows, the real app: two songs play from their sound in the minimised window, one after the other. Mac at GitHub: files, a mixtape,
  the stereo, updating and uninstalling.
- 2.8.0 on the owner's Android phone, 30 Dec 2026: songs go on with the screen locked, with a small gap between two; downloads play offline; of five
  songs from a Spotify link four were right, and the fifth was a concert version, which 2.9.0 fixes.
- Sound only, 29 Dec 2026, 915 automated tests pass. The real app on Windows, started from nothing: a song was heard after 6 seconds and took
  1.6 MB; downloaded with its video (26 MB), it played, went to 2:00, and the video was seen beside the sound.
- The same on the Android emulator, release build. The video of a downloaded song was seen there. The first sound took longer than 45 seconds
  once and broke off once, so YouTube's player began. After leaving the app, one song went on from its sound at the same spot. The next was
  refused its sound with a robot check, and YouTube's player played it out of sight, as it did for 28 seconds with the sound blocked on purpose.
  The change took 5 seconds of silence with YouTube's player, and 24 with the sound. The video download broke off once as well; such a break is now tried once more.
- yt-dlp on the Android emulator, 29 Dec 2026, the release build: a song of 3:34 came whole (3.4 MB) in about 35 seconds the first time, played
  from its file and went to 2:00. Before that it played from YouTube behind the cover.
- yt-dlp on Windows, 29 Dec 2026, the real app: it fetched yt-dlp by itself, downloaded a song of 4:24 whole (4.3 MB), played the file and went to
  2:00. A song that is not downloaded played on for minutes in the minimised window, and the next one followed.
- Downloads, 29 Dec 2026: 846 automated tests pass. One real video came whole in 6 seconds (`tool/download_check.dart`); two other tries met
  the robot check, and the app said so and kept nothing. The real app on Windows plays a file of the same kind made for the purpose, and goes to
  another place in it (`tool/download_play_check.dart`).
- 2.7.5: 817 automated tests pass. Real playlists open by their link: one of 182 songs, one from YouTube Music, an album, a short one, and
  one that does not exist (`tool/playlist_check.dart`).
- 2.7.4: 812 automated tests pass, some with what YouTube really answered. Ten songs looked for on the real YouTube (`tool/match_check.dart`):
  all ten are the original, five of them by their number; one was rightly left to be checked, as the list named the band differently.
  Twelve uploads by labels, half of them Japanese, all play in the real app on Windows (`tool/youtube_check.dart`, mode `labels`). On GitHub's
  computers YouTube refuses one of them (150) or does not start at all, as it did before with other songs. The import from a pretend Spotify picks the
  right recording on Windows, on a Mac and on an Android emulator.
- 2.7.3, uninstalling: Android's emulator, from Settings until the app is gone. Windows: the real uninstaller under another name, with the app still
  open, a file in use and started from its own folder. Mac at GitHub: the real app, several times in a row (`tool/uninstall_check.dart`).
- 2.7.3: 798 automated tests pass. From a pretend Spotify to a mixtape with a song found on YouTube: the real app on Windows, on a Mac and on
  an Android emulator at GitHub, there with the way back from the browser through the system.
- 2.7.2: the owner's phone and PC are in sync over the real Google (27 December).
- 2.7.2: 781 automated tests pass, analyzer clean. Windows, the real app: all kinds of files, a mixtape, sync over a pretend Google, a YouTube song.
  Mac at GitHub: the same, but YouTube's song stays on loading there. Android emulator at GitHub: the same with a YouTube song in all four runs, and
  on Google's real sign-in page letters can be typed and deleted, and going back asks first. Nobody signed in there.
- 2.7.1: 779 automated tests pass, analyzer clean. The real Google knows the key and gives out codes for the sync and for YouTube playlists.
- 2.7.0: 777 automated tests pass, analyzer clean. An independent review of the sync found ten faults, three of which could have lost
  songs: closing during a round, a failed save, and dropping a song that was picked up. All are fixed, each of the three with a test.
- 2.7.0 on Windows, the real app: MP3, AAC, ALAC, FLAC, OGG, Opus and WAV play, know their length, seek and end; an odd file name; a damaged
  file says so; a mixtape with all its moves; two libraries in sync over a pretend Google; a playlist from a file; a YouTube song.
- 2.7.0, Mac, on GitHub's computer: the same songs, mixtape and sync, all with exact lengths. YouTube's song stays on loading there.
- 2.7.0, Android emulator, release build: the same, and a YouTube song, here and at GitHub. There the released APK also took the place of 2.6.0 and opened.
- The Windows setup and the APK of 2.7.0 were built from `fc6c69c`. What came after it changes only the Mac app and the checks.
- 2.6.0: 703 automated tests pass, analyzer clean. Two independent security reviews, of the app and of everything around it: nothing
  that lets others run programs, read files or take over an account. What they did find in the app is fixed: a prepared backup could
  break the Search page or turn off the search for updates, an old browser folder could keep a sign-in, and smaller things. None of
  the 130 packages has a known vulnerability (OSV), but mpv on Windows is from 2023, so only known kinds of songs get to it.
- 2.6.0 on Windows, the real app: files, a mixtape with all its moves, the sounds, a playlist from a file whose songs are found
  on YouTube, search, a YouTube song.
- 2.6.0, Android emulator, release build: update from 2.5.1 with the color kept; two typed songs are found, become a mixtape,
  play, and are there after a forced stop.
- 2.6.0, Mac, on GitHub's computer: the same as on Windows, but its YouTube song may not be played outside YouTube, so a song on a
  Mac is still to be heard. An update is fetched and its window opens.
- 2.5.1, Mac, on GitHub's computer: the app fetched 2.5.1 from inside itself and opened its window.
- 2.5.1: 574 automated tests pass, analyzer clean.
- 2.5.1 on Windows, the real app: files, a mixtape with all its moves, the sounds, search, a YouTube song. On GitHub's Mac the same,
  but its YouTube song stayed on loading.
- 2.5.0: 570 automated tests pass, analyzer clean.
- 2.5 on Windows, the real app: an old playlist becomes a mixtape with its songs; files play, pause and end; side B follows by
  itself; swapped, rewound and repeated by hand; the sounds; search; a YouTube song.
- 2.5, taking over from SoundLounge on Windows, with stand-ins for both programs: the old program, folder and shortcuts go, the
  choice of a desktop icon stays, installing again and uninstalling work.
- 2.5, Mac, on GitHub's computer: the same with files and a mixtape; the window and the stereo; an update is fetched and its window
  opens. YouTube's player answered there, but refused the song it was given, so a song on a Mac is still to be heard.
- 2.5, Android emulator, release build: update from 2.4 with a playlist, which is a mixtape afterwards and plays a YouTube song.
- 2.4: 448 automated tests pass, analyzer clean.
- 2.4 on Windows, the real app: files play, pause and end; a tape loads, is swapped, rewound by hand and by repeat; search; a YouTube
  song. About 250 MB of memory. The last small changes before the release were checked by the automated tests only.
- 2.4, Mac, on GitHub's computer: the same with files and a tape, and search. YouTube's player opened with the right song but stayed on
  loading there; whether that is the data centre or the app is not known.
- 2.4, Android emulator, release build: update from 2.3 with a tape kept, search while typing.
- 2.3: 410 automated tests pass, analyzer clean. An independent review found 11 faults; all are fixed.
- 2.3 on Windows, 1920x1080 at 125%, in the real window (debug build): filling the screen and back to the same place by key,
  button and system shortcut, minimised, hidden and closed while large. A YouTube song played on through six switches.
- 2.3 on Windows, release build: a YouTube song played on into the stereo and back, and the window returned to its place.
- 2.3, Android emulator, release build: update from 2.2 with the library kept, a YouTube song, an own file in the background,
  headset and media keys, and the notification's pause button.
- 2.2: 299 automated tests pass, analyzer clean. Tests of removed features went with them.
- 2.2 on Windows, 1920x1080 at 125%: starts at 261x408, remembers its place.
- 2.2, YouTube on Windows: all 20 well-known songs played at the starting size.
- 2.2, signing in on Windows: Google's window opens with the player's profile, and the app notices when nobody signed in.
- 2.2, Android emulator: update from 2.1 with the library kept, a YouTube song plays, and pauses on leaving the app.
- 2.1, not repeated since: YouTube pauses when minimised, and a song chosen while minimised does not start.
- 2.1, Windows, real window: start, smallest and wide shapes, see-through corners, dragging, resizing, minimising, closing to the tray, second start.
  Playing in the tray takes about 2% of one processor core and no graphics.
- 2.1, Android emulator, release build: update from 2.0.0 with the library kept, 40 s with the screen off, next with the screen off,
  YouTube (plays, docks, pauses on leaving), a new playlist after a forced stop. Screen off: about 2.5% of one core. Paused: nothing.
- 2.3, Mac, on GitHub's computer: builds, starts, fills the screen as the stereo and goes back to its place.
- 2.1, Mac, on GitHub's computer: builds for Intel and Apple Silicon, starts without a frame, menu bar and Dock icons show.

## Not checked

- 2.7.4: whether the real Spotify gives the number of the recording to this app. Without it, songs are found by their words.
- 2.7.3: pressing Uninstall in the installed Windows app itself, and the real Google putting the folder in the bin; a pretend Google does.
- 2.7.0: running the Windows setup over an older version, and whether a library is kept through Android's update; neither has changed.
- Spotify: the real one, apart from it knowing the key. How it answers accounts it does not let in is not in its guide, so those messages are a guess.
- Why YouTube's song once stayed on loading, and once stopped to load after 3 seconds, on GitHub's Android emulator on 27 December. It played in the runs before.
- 2.6.0: signing in to Google or Spotify for playlists, and the way back into the Android app from Spotify's page.
- 2.5.1 on Android: only its signature, version and contents were looked at.
- 2.3 on the Mac: the full screen's animation, switching during a song, and typing after coming back.
- On a real phone: unplugging headphones, calls, battery use.
- Mac: a YouTube song playing to the end, how the music and the tape sounds are heard, dragging and resizing, menu bar icon, own files.
- Windows: clicking through the tray menu, other display scalings, a second monitor.

## Before sharing beyond personal use

- The APK is signed with this computer's debug key. An update must be signed with the same key, so make a proper one first.
- The Windows installer is unsigned, so SmartScreen may warn. The Mac app is not notarised.
  Without warnings: Windows through the Microsoft Store as MSIX (Microsoft signs it), Mac with a paid Apple developer membership.
  Free signing for open source (SignPath) needs an open source licence here, and Windows still warns until the name is known.

## Building

- See the README. Every version becomes a GitHub release with the Windows setup, the APK and the Mac disk image.
- A build contains the path of its folder and, since nativeapi 0.6.4, that of the packages. For a release, build a clean copy (`git archive`)
  in a folder that names nobody, for example through a `subst` drive, with `PUB_CACHE` in it as well. Android then needs `kotlin.incremental=false` in the copy's `gradle.properties`.
- Memory was tight on the first computer: run one build or the emulator at a time.
- Gradle's download can time out when one of GitHub's servers is unreachable. Fetching the zip into its folder under
  `~/.gradle/wrapper/dists` with curl helps; Gradle checks it.
- The README's pictures: `flutter test test/stereo/store_shots_test.dart test/stereo/store_clips_test.dart` (the second films the moving ones), then `python packaging/pictures.py`.
- `app/tool/youtube_check.dart` plays 20 well-known songs silently to see whether YouTube's player still works.

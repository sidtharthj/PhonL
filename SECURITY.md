# Security

## Reporting a problem

Please use **Report a vulnerability** under this repository's Security tab. It opens a private report that only
the maintainer can read. Do not put the details in a public issue. Only the latest version gets fixes.

**SoundLounge 1.0 to 1.2 are not safe to run any more.** They were another program, which other devices in the same network
can reach. A newer version does not remove them: uninstall "Sound Lounge" in Windows' settings. That can also delete the music
it downloaded, so copy `%LOCALAPPDATA%\SoundLounge\downloads` first if you want to keep it.

## What the app protects

- **Your accounts.** PhonL needs none. You sign in only for the sync or to bring in your own playlists, on Google's or Spotify's own page in your
  own browser, so PhonL never sees the password. YouTube's player inside the app is always a guest. Up to version 2.8 it could be
  signed in; 2.9 ends such a sign-in and deletes its cookies when it first starts.
- **Your playlists.** In builds that have [keys](docs/KEYS.md) for it, you can sign in to have your YouTube or Spotify playlists
  read. PhonL may only read them, keeps the sign-in in memory and never on disk, and
  forgets it when it closes or you sign out. Playlist files are read on the device and sent nowhere;
  to find a song, its title and artist are searched for on YouTube.
- **Your sync.** Only in builds with those keys, and only once you sign in to it. Google then lets PhonL see the files it has made itself in
  your Drive, in a folder called PhonL, and nothing else there. In them are your mixtapes, likes, recent songs, past searches and settings, not your music
  files or where they are. The sign-in is kept on the device: on Windows locked to your Windows account, on Android and Mac in the
  app's own storage. PhonL's backup file and Android's backups leave it out, and so does the move to a new phone; Time Machine on a Mac does not. What comes back from the folder is checked like a
  backup from a stranger, as other apps that you let into your Drive can change it. Google can read what is in the folder; it is not encrypted beyond what Google does.
- **Your files.** The app only reads the songs you add. Backups and mixtape codes do not contain where they are.
- **Downloads.** Songs come only from YouTube's own servers, as sound, and with the video only when you ask for it. They are looked at before they
  are kept. They and their covers stay in the app's folder on this device, and uninstalling with everything takes them away.
- **yt-dlp**, the program that fetches the sound. On Windows the app takes it from its makers' releases on GitHub, over HTTPS, and only when it has the
  SHA-256 they give for it. In the Android app it is built in, and newer versions come from the same place over HTTPS, but there no
  checksum is compared. The Mac app does not have it.
- **What others send you.** Mixtape codes, backups and playlist files are checked for size and content. The app rebuilds the
  addresses in them from the video's id, so they cannot send you, or the app, anywhere else. A backup sets only looks,
  sounds and past searches. A file that calls itself a song but does not begin like one is not opened.
- **The connection.** HTTPS only, except for the page on your own computer that Spotify's sign-in comes back to. The app itself talks to YouTube and YouTube Music, to GitHub to ask for a newer version, which can be turned off, and for yt-dlp,
  to Spotify when you open a Spotify link, and to Google's or Spotify's interface only after you sign in to the sync or to read your playlists. It has no usage statistics or adverts of its own. YouTube's player sees what Google's player sees on any website.

- **Updates.** The app only takes a new version from this repository's releases, over HTTPS, and only when the file
  has the length and the SHA-256 that GitHub gives for it, looked at again right before it is installed. Nothing is installed until you press the button. Android
  also insists on the same signing key. Whoever can publish releases here can reach every copy that is updated.

## What it does not protect

- Anybody who can use your account on the computer can read the app's library, its browser data and its sign-in to the sync.
  They are not protected beyond what the system does.
- YouTube's player shows YouTube's adverts and follows Google's privacy policy. An advert you click opens in
  your own browser.
- Your own songs are read by the system's decoders, or by mpv on Windows. A prepared file could abuse a mistake
  in them, so add files from people you trust. PhonL builds [its own mpv](app/windows/mpv/README.md) with only the decoders for the
  songs it takes and no network, and opens no other kind of file with it.
- The Windows and Mac downloads are not signed, so the system warns about them and cannot tell a changed copy
  from the real one. Only download them from this repository's releases.

## Signing the Android app

The releases so far are signed with the debug key of the computer that built them. To make a key of its own,
run this and keep the file and its password somewhere safe, outside the repository:

    keytool -genkeypair -v -keystore phonl.jks -alias phonl -keyalg RSA -keysize 4096 -validity 10000

Then create `app/android/key.properties`, which Git ignores. Use forward slashes in the path:

    storeFile=C:/safe/place/phonl.jks
    storePassword=...
    keyAlias=phonl
    keyPassword=...

Android only updates an app that was signed with the same key. Whoever has an older version must save a backup,
remove the app and install the new one.

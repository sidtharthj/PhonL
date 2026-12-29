# Keys for sync and your own playlists

PhonL can keep your mixtapes, likes and settings the same on all your devices through your Google account, read the playlists
in your YouTube and Spotify accounts, and search with Google's official interface. For that it needs keys: a name tag that
tells Google or Spotify which app is asking. Only the owner of an account can make one. Without them everything else works,
and the rows for it are not shown. Playing, downloading and playlists from a link or a file never need a key.

Google's are free; Spotify wants you to have Premium. A key opens nobody's account. Everybody still signs in themselves, on
Google's or Spotify's own page: once per device for the sync, and each time PhonL is opened for the playlists.

## Google (sync and YouTube playlists)

1. Open [console.cloud.google.com](https://console.cloud.google.com), sign in, and make a new project. Name it `PhonL`.
2. Open **APIs & Services > Library**. Look for **Google Drive API** and press **Enable**: that is for the sync. Then do the same
   with **YouTube Data API v3**: that is for the playlists.
3. Open **Google Auth Platform** (in some places it is called *OAuth consent screen*) and press **Get started**.
   App name `PhonL`, your e-mail twice, audience **External**.
4. Under **Branding**, fill in these three as well and press **Save**. The page does not say so, but without them **Publish app** stays grey.
   - Application home page: `https://github.com/sidtharthj/PhonL`
   - Application privacy policy link: `https://github.com/sidtharthj/PhonL/blob/main/docs/PRIVACY.md`
   - Authorized domains, **Add domain**: `github.com`

   Leave the logo empty: with one, Google wants to verify the app.
5. Under **Audience**, press **Publish app**, so that it says **In production**. While it says *Testing*, Google ends every
   sign-in after seven days, and the sync with it. You do not have to send anything in for verification.
6. Under **Clients**, press **Create client** and choose the type **TVs and Limited Input devices**.
7. Copy the **Client ID** and the **Client secret**.

The sync asks only for the files it makes itself in your Drive, so Google signs you in without further ado. For the playlists Google may warn
that it has not verified the app. It is your own app: press **Advanced**, then **Go to PhonL**. Google lets at most 100 people
do that for one project.

The sync's sign-in stays until you end it. **Stop on this device** ends it on that one. To end it everywhere at once, remove
PhonL at [myaccount.google.com/connections](https://myaccount.google.com/connections).

Google allows 100 searches a day for the whole project. Reading playlists that are on YouTube already needs none of them.

**Keep this project.** The sync's files belong to it, and a key from another project cannot see them. Google also deletes keys that
nobody has used for about six months, after an e-mail.

## Spotify

Spotify gives keys to accounts with Premium, for you and up to five others, whom you add under **User Management** there.
Everybody else can still paste the link of a public playlist, for its first 100 songs, or bring in the file from Spotify's **Download your data**.

1. Open [developer.spotify.com/dashboard](https://developer.spotify.com/dashboard), sign in and press **Create app**. Name `PhonL`.
2. Add both redirect addresses, exactly like this:
   - `http://127.0.0.1:8934/callback`
   - `phonl://spotify-callback`
3. Tick **Web API** and save.
4. Copy the **Client ID**. The secret is not needed.

## When something changes

- The app's name, its page or the address of the privacy page: change it under **Branding**.
- PhonL stores or sends something new, or asks Google for more: change [Privacy](PRIVACY.md) in the same version. Another kind of access also has to be
  allowed for this type of client, which only a few are, and another Google service has to be enabled in the **Library**.
- The secret got into the wrong hands: make a new one under **Clients**, build and release. Older copies stop syncing once the old one is deleted.

## Using them

Make a file `app/keys.json`. Git ignores it. Leave out what you do not have.

```json
{
  "GOOGLE_CLIENT_ID": "...apps.googleusercontent.com",
  "GOOGLE_CLIENT_SECRET": "...",
  "SPOTIFY_CLIENT_ID": "..."
}
```

Then add `--dart-define-from-file=keys.json` to `flutter run` or `flutter build`. For the Mac app that GitHub builds, put the
same three names under **Settings > Secrets and variables > Actions** of the repository.

A key in an app can be read by anybody who takes the app apart. That is expected for this kind of key: it says which app is
asking, and opens nothing by itself. Somebody could use up its 100 searches of the day, though.

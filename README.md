# GlassLyrics for iOS

A native SwiftUI iOS app inspired by Spicetify's **Beautiful Lyrics** and **Glassy** themes — featuring a dynamic swirling album-art background, frosted/liquid glass UI, glowing synced lyrics with depth-of-field blur, live Spotify sync, and standalone song search.

## Features
- **Dynamic Swirling Glass Background**: Extracts a live 4-color palette from the current track's album art and animates morphing blurred layers.
- **Beautiful Lyrics Engine**:
  - Smooth spring-animated active lyric focus with subtle glow.
  - Depth-of-field blur on inactive lines (customizable in Settings).
  - Word-by-word karaoke highlight when enhanced LRC timestamps are available.
  - Pulsing instrumental interlude dots (`•••`) during musical breaks.
  - Tap any lyric line to seek; double-tap anywhere for **Cinema Mode**.
- **Live Spotify Sync (OAuth PKCE)**: Follows your currently playing Spotify track in real time with 30fps local progress interpolation and playback controls.
- **Standalone Song Search**: Search any song via LRCLIB + iTunes high-res album art without needing Spotify connected.

---

## How to Build & Install on iPhone (from Windows!)

Since you're on Windows without a Mac, this project includes an **XcodeGen** spec and a **GitHub Actions** workflow that compiles the `.ipa` in the cloud for free:

1. **Push this folder to a GitHub repository** (public or private).
2. Open your repo on GitHub → **Actions** tab → run **Build iOS IPA** (it also runs automatically on push to `main`).
3. Download the **`GlassLyrics-IPA`** artifact and unzip **`GlassLyrics-unsigned.ipa`**.
4. **Sideload onto your iPhone** using one of these Windows tools:
   - **[Sideloadly](https://sideloadly.io/)** (easiest on Windows — plug in iPhone via USB, drag in `GlassLyrics-unsigned.ipa`, sign with your Apple ID).
   - **[AltStore](https://altstore.io/)** or **SideStore** (auto-refreshes over Wi-Fi).
5. On your iPhone, go to **Settings → General → VPN & Device Management** and trust your Apple ID developer profile.

*(If you have access to a Mac with Xcode, just run `brew install xcodegen && xcodegen generate`, open `GlassLyrics.xcodeproj`, select your iPhone, and press Run.)*

---

## Connecting Spotify Live Sync

1. Go to the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and click **Create app**.
2. Set **Redirect URI** to:
   ```
   glasslyrics://callback
   ```
3. Check **Web API**, save the app, and copy your **Client ID** (no Client Secret is needed — GlassLyrics uses OAuth 2.0 PKCE).
4. Open **GlassLyrics** on your iPhone → tap the **Settings** button (sliders icon) → paste your **Client ID** → tap **Connect Spotify**.

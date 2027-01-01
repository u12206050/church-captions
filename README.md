# Church Captions

Live captions for church, on a Mac, an Android phone, an iPhone or a Windows computer. It writes down
what is said, shows who is speaking, and puts the Bible verse being read beside the text. It listens to
English or Norwegian, and shows English or Norwegian. Once set up it needs no internet, and no sound
leaves the device. On a computer it can also share the text with people's own phones.

**Licence:** free to test for less than 32 days, then [US$100, paid once](LICENSE.md). This is not open source.

**State:** runs on an Apple silicon Mac and on an iPhone (tried on an iPhone 16 Plus with iOS 27). The
Android app has been tested on virtual phones with Android 10 and 15, not yet on a real one. The Windows
app is built and tried on GitHub's Windows Server 2025, with recorded sound and without a graphics card: not yet with a
microphone, the computer's own sound, or an ordinary Windows 10 or 11 computer.

## Build it

**Mac** (Apple silicon, macOS 15 or later): install [Blood 0.0.28](https://blood-lang.org) and Xcode's
command line tools, then

```bash
scripts/mac.sh
```

This makes `dist/Church Captions.app`. The first run downloads about 640 MB of speech models, for English.
For Norwegian speech, run `scripts/mac.sh norwegian` (about 600 MB) or `scripts/mac.sh both` (about
1.1 GB). `scripts/fetch.sh norwegian` adds Norwegian later without building again; open the app again
after it.

The app has everything inside: the speech models on your Mac and Cloudflare's program for sharing. To use it on
another Mac, copy the app there. It is signed for your own Mac only, so the first time, macOS asks you to
allow it under System Settings, Privacy & Security.

To sign it for other people's Macs, have a "Developer ID Application" certificate from Apple in your keychain and run

```bash
SIGN_AS="Developer ID Application" scripts/mac.sh both
```

macOS still asks the same question until Apple has checked the signed app ("notarizing").

**Windows** (10 or 11, 64-bit): install Blood 0.0.28, LLVM, and Visual Studio Build Tools with the C++
desktop workload. From the "x64 Native Tools" prompt:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows.ps1
```

This makes `dist\ChurchCaptions\ChurchCaptions.exe`. Add `norwegian` or `both` at the end for Norwegian
speech. The folder `dist\ChurchCaptions` has everything inside, so copy the whole folder to use the app on
another computer.

**Android** (9 or later, 64-bit): needs the Android SDK with its NDK, and Java 17. It uses no Gradle.

```bash
scripts/android.sh
```

This makes `dist/Church Captions.apk`. Copy it to the phone and open it there, or connect the phone
with USB debugging on and run `adb install -r "dist/Church Captions.apk"`.

**iPhone and iPad** (iOS 18 or later): needs Xcode 26 and `xcodegen`.

```bash
scripts/ios.sh
```

Then open `phone/ios/ChurchCaptions.xcodeproj`, pick your team under "Signing & Capabilities", and
press Run with the phone connected.

## On a phone

The first time, choose the languages and press **Download** to fetch the speech files (637 MB for English,
599 MB for Norwegian, best over Wi-Fi). The other language is fetched when you first choose it. Then press
**Start**. Listening goes on while you use another app or the screen is off. On Android a notice shows
the verse being read and has a **Stop** button.

- **Menu** has the languages, layouts, colours, finding a verse, earlier verses, adding a Bible, and saving.
- Only the microphone can be the source. Phones do not let one app listen to another's calls and most
  other sound.
- Who is speaking shows up to half a minute late. Doing it at once would need more than one whole
  processor core all the time, and empty the battery.
- A phone call, or another app that records, takes the microphone away for as long as it lasts.

## Use it on a computer

1. Press **Microphone** to choose where to listen: a microphone, or the sound playing on the computer.
   A cable from the church sound desk is much better than a microphone across the room.
2. Press **Start**. The computer asks once for permission.
3. Press a speaker's name to change it. The new name goes on everything that person says.

| | |
|---|---|
| **Latest** | Only the last few sentences, very large |
| **Paragraphs** | Easy to follow and scroll back through |
| **Full page** | As much text as fits |
| **A−  A+** | Smaller or bigger text |
| **English → Norsk** | The language spoken, and the language shown |
| **Display** | Colours, bold, calmer text, where verses appear, interpreter, full screen |
| **Share** | Let people read along on their own phones, or put subtitles on a video stream |
| **Save** | Save, copy or clear the text |

In a smaller window some of these are in **Display**.

Keys, with Cmd on a Mac or Ctrl on Windows: `R` start or stop, `+` `-` text size, `1` `2` `3` layout,
`B` verses, `H` hide the buttons, `S` save. `F11` is full screen.

When a verse is named or read, the passage appears with the verses around it, and the verses that
have been read are highlighted, the one being read now in bold. It moves on with the reader, and back
when a verse is read again. **Before**
and **After** move it by hand; **Follow the reading** hands it back. Spoken references are written the
printed way: "John one verse sixteen" becomes "John 1:16". "The last verse in John 21", "the
first two verses of Psalm 23" and "the first verse in Genesis" work too. So does a book named a
little earlier ("what Luke said about it in the second chapter, verse 3"), and so do "the next
chapter" and "the 23rd psalm".

"The beginning of Luke 5", "the end of Romans" and "the next chapter" turn the passage to that place at
once, and it moves on when a verse is named or read.

## English and Norwegian

Choose the language spoken and the language shown. Buttons, messages, Bible and references follow the
language shown, and both can be changed while listening.

| Spoken | Shown | What you get |
|---|---|---|
| English | English | The words, with the KJV, BSB or WEB |
| Norwegian | Norwegian | The words, with the Norwegian Bible of 1930 |
| Norwegian | English | The words translated, with the same verse from an English Bible |
| English | Norwegian | The words translated, with the same verse from the Norwegian Bible |

- **Translating** uses Apple's own translation, on the device. It needs macOS 26 or later, or iOS 18 or
  later, and the two languages downloaded once in the system settings, under Translation Languages.
  On Android, Windows and an older Mac the Bible, references and buttons are in the language shown, but
  the words stay as they were said, and the app tells you so.
- A translated sentence comes a little after the words, and can be wrong. The Bible verse never is
  translated: it is taken from the Bible in the language shown.
- Norwegian is written as Bokmål, also when dialect is spoken. There is no Nynorsk Bible in the app.
- Spoken references work in Norwegian too: "Johannes tre seksten" becomes "Johannes 3,16", and "Efeserne
  6 fra vers 10 til vers 17", "det siste verset i Johannes 21", "fra begynnelsen av Lukas 5" and "i slutten
  av Romerbrevet … vers 6" are found.

## Sharing with phones

Connect the computer to the sound desk, press **Share**, then **Start sharing**. Send people the link, or
let them scan the QR code. They read along in the browser of their phone, tablet or computer, with nothing
to install, and set their own text size, colours, and whether to see all the text or the latest sentences.

There are three ways in. The church Wi-Fi is always on while you share, beside one of the other two:

- **A quick tunnel**, for a link that works everywhere without an account. Cloudflare's program for it,
  cloudflared, is inside the app, and **Start sharing** opens the tunnel itself. The link takes about 20 seconds, is **a new one each time you start**, and
  stops working when you stop sharing. Cloudflare means quick tunnels for trying things out: it promises no
  uptime, and lets through 200 requests at a time, which probably means about 200 readers. By using it you
  accept Cloudflare's terms.
- **The online relay**, for a link that stays the same every week, until you press **New link**. It is a small
  program on your own Cloudflare account; the free plan should be enough for a church. Set it up once with
  `scripts/relay.sh` on the Mac with the app; it asks you to sign in to Cloudflare. On another computer, press
  **Share**, then **I have a set-up code**, and paste the code (the line in `relay.txt`, see below). With a relay, no tunnel is opened.
- **The church Wi-Fi**, straight from this computer. It works without internet. If the internet fails, the
  page offers it to people in the church by itself. **Only on the church Wi-Fi** shares nothing online.

Good to know:

- **Who can read:** anyone who has the link. It cannot be guessed. **New link** ends the old one.
- **The tunnel** leads only to the page of the captions, not to anything else on the computer. It closes when
  you stop sharing or close the app, also if the app crashes. If it has to start again by itself, the app
  tells you that the link is new.
- **What is sent:** the text on screen, speaker names if they are on, and the Bible passage. Never sound.
  Online it goes by way of Cloudflare.
  The relay keeps the last 40 paragraphs in memory while you share, for people who come late, and
  writes nothing down. People can still copy or photograph what they read, as with anything on a screen.
- **Pause** for something private. What is said during a pause is never sent, also not afterwards. Nor is
  what was said before you started sharing.
- **Allow connections:** the first time, the computer may ask whether Church Captions may accept incoming
  connections. Choose Allow, or the Wi-Fi page will not open. A guest Wi-Fi that keeps devices apart
  blocks it as well.
- On the Wi-Fi page a phone's screen can go dark by itself. The internet page keeps it on.
- The set-up code in `~/Library/Application Support/ChurchCaptions/relay.txt` (`%LOCALAPPDATA%\ChurchCaptions`
  on Windows) lets a computer write to your links. Treat it as a password. To replace it, delete the file
  and run `scripts/relay.sh` again.
- A Bible you added yourself, such as the NKJV, is quoted to readers too. Check that your licence allows it.

**Tried:** the whole chain on one Mac, with 500 made-up readers on the Wi-Fi server, a cut connection and a hidden
window. A real quick tunnel, for about a minute with a few readers, and on one real phone. Not yet tried: many
readers through a tunnel, a whole service through one, the relay on the internet, and a real sound desk.
On Windows, sharing was tried with a stand-in for the tunnel, also when the app crashes, but not with a real link.

## Subtitles for OBS and other video programs

Press **Share**, **Video and OBS**, then **Start subtitles**. From then on it starts with the app, and the links
stay the same, until you press **Stop subtitles**. There are three ways to use them, also at the same time:

- **On the picture, for everybody.** In OBS, press **+** under Sources, choose **Browser**, paste the link, and set
  1920 × 1080. The page is see-through, with the last two lines at the bottom, and is empty when nobody
  speaks. It works in any program that can show a web page on top of a picture, such as vMix. If OBS was open
  first, press **Refresh** on the source. To change the look, use the source's Custom CSS, for example
  `body { --size: 5vw; --lines: 3; --bottom: 10vh; --color: #ff0 }`.
- **Closed captions, which viewers turn on and off.** In OBS 28 or newer, open **Tools, WebSocket Server Settings**, turn
  the server on, press **Show Connect Info**, and copy the password into **Connect to OBS…**. OBS then puts the
  captions inside the stream it sends (CEA-608), but only while it is streaming, not while it records.
  They are plain letters without æ, which becomes ae.
  - *Nimble Streamer* reads them from the stream it gets from OBS. To give web players ordinary subtitles, turn
    on **Generate WebVTT subtitles from CEA-708** in WMSPanel, under Live Streams Settings.
  - *YouTube* shows them when **Closed captions** is on in the stream's settings and set to **Embedded 608/708**, but not with
    ultra-low latency.
- **For another program or website.** The third address is a stream of server-sent events that any page or program
  may read. Each line comes once, when it is finished, with times in seconds since listening began:

  ```js
  new EventSource('http://localhost:PORT/CODE/feed').onmessage = e => console.log(JSON.parse(e.data))
  // { id: 16, start: 34.73, end: 38.12, text: "Gospel of John 3:16." }
  ```

  An event named `here` comes every 15 seconds, so that a program can tell silence from a broken line.

Good to know:

- A line in a video cannot be taken back, so words wait until they have settled. In our recordings a line came
  about 2.3 seconds after it was said, and up to 3.5 with a strong accent. To line them up, delay the
  picture and sound in OBS by as much.
- **Pause** stops both the phones and the video. What was said before you started never goes out.
- The links work on this computer and its network. The internet link for phones does not lead to them.
- The password for OBS is kept in `obs.txt`, next to `relay.txt`. Treat it as a password.
- With an interpreter, some nonsense from the other language can slip through in the first minute, before the
  app knows the voices, and on video it cannot be taken back.

**Tried:** the page in Chrome, and the closed captions with a stand-in for OBS made from its documentation. Not yet
tried: OBS itself, Nimble and YouTube. On Windows only the page and its feed were tried.

## Calmer text

While somebody speaks, the app keeps improving the last sentences. For some people that makes the text hard to
follow. Under **Display** on a computer, or **Menu** on a phone, choose how long the words wait: 1, 2, 4 or 6 seconds.
Then they come that much later (and about half a second on top), and stay as they are.

- What is certain already does not wait, so after a pause the text can come sooner.
- A wrong word is still put right, but only when it is certain and has been so for a few seconds. A
  comma alone never changes what is on screen. The saved text gets it all.
- 2 seconds is a good start. Longer helps when the speaker has a strong accent, or two talk at once.
- On a computer it goes for people's phones too (see **Share**). Verses at the side still come at once, and
  subtitles for video have a wait of their own.

Measured on recordings of 45 to 52 seconds, as the number of times something on screen was rewritten:

| | Off | 1 s | 2 s | 4 s |
|---|---|---|---|---|
| Clear English | 16 | 0 | 0 | 0 |
| Norwegian | 30 | 1 | 1 | 1 |
| English with a strong accent | 46 | 5 | 4 | 3 |
| An interpreter who talks at the same time as the speaker | 93 | 16 | 10 | 7 |

## With an interpreter

Turn on **When someone interprets, show only the English** (under **Display** on a computer, **Menu** on
a phone) when one person speaks another language and somebody else says it again in English. The other
language is left out, and "Waiting for the English…" shows while it is spoken. Turning it off again
brings back everything that was left out. With Norwegian as the language spoken it keeps the Norwegian
instead.

- It goes by the words, not the accent: an interpreter with a strong accent is not left out for it.
- Swedish and Danish are too close to Norwegian to be left out.
- It is off to begin with, because now and then it leaves out a word it should keep, or lets through a few
  words of the other language. That happens most when both talk at once.
- It works best when the two have clearly different voices. If they sound alike it can take a few
  sentences before the English appears, and more of the other language gets through. On a phone, where
  voices are recognised half a minute late, words can still appear or go within that time.

## Add the NKJV or another Bible

The KJV, BSB and WEB are included, and the Norwegian Bible of 1930. The NKJV is under copyright, so it is not. If you have a licensed
copy, save it as plain text named `NKJV.txt`, one verse to a line:

```
GEN 1:1 The first verse
GEN 1:2 The second verse
```

On a phone, press **Menu**, then **Add a Bible from a file**. On a computer, put it in
`~/Library/Application Support/ChurchCaptions/bibles/` on a Mac or
`%LOCALAPPDATA%\ChurchCaptions\bibles\` on Windows, and start the app again. `NIV`, `ESV`, `NLT`,
`NASB`, `CSB` and `AMP` work the same way, and in Norwegian `BIBEL2011`, `NB88`, `BGO`, `BIBEL1978` and
`BIBEL1985`. Book codes are the ones in `assets/bibles/KJV.txt`.

## What to expect

- The speech models do not stream. The app gets live text by transcribing the current sentence again
  and again, so the last few words can change as more is heard.
- Each finished stretch is transcribed once more together with the one before it, for context. Bible
  names and quoted verses are then checked against the Bible.
- Speakers are told apart by voice, up to eight. Very short remarks, singing and people talking at the
  same time will confuse it. Names are not remembered after the text is cleared or the app is closed.
- Norwegian is harder than English. In tests with recorded Norwegian, about 7 words in 100 were wrong
  when reading aloud, and 14 to 22 in free speech, most with echo in the room.
- It writes down the language you chose. Others come out in their own words or as nonsense, unless they
  are left out (see "With an interpreter").

## For developers

```bash
blood test
```

`listener.blood` turns sound into words, `language.blood` tells the language spoken from others,
`norwegian.blood` knows Norwegian numbers, books and Bible words, `translator.blood` translates,
`session.blood` finds verses and repairs words, `view.blood` draws.
`share.blood` decides what readers get and `link.blood` sends it; the page they read is `assets/viewer.html`,
and `relay/` holds the relay with its own checks.
`subtitles.blood` cuts finished lines for video, `video.blood` keeps them apart from what phones get, `obs.blood` talks to OBS, and
`assets/subtitles.html` is the page for the picture. `native/` holds the small C layer for sound and the speech engine. `phone.blood` runs the same
core on phones: text commands in, a JSON picture of the screen out. The screens themselves are in
`phone/android` (Java) and `phone/ios` (SwiftUI).
The icon is drawn in `assets/icon.svg`. The `icon` and `AppIcon` files beside it, and the one for Android in
`phone/android/res/drawable`, are made from it.

`--play talk.wav` plays a recording into the app at normal speed, `--example` shows a sample service,
and `--cpu` keeps the speech engine off the graphics chip. `--share` starts sharing at once, and
`--settings FILE` and `--relay FILE` use other files than your own. `--share` opens no tunnel unless
`--tunnel FILE` says which cloudflared to use; a script that behaves like it will do. `--video` starts the
subtitles at once, and `--obs FILE` holds another password for OBS.

## Licence

Church Captions is not open source. You may test it for free for less than 32 days. Any other use of the app or the
code costs US$100, paid once: see [LICENSE.md](LICENSE.md) and [PAID-LICENCE.md](PAID-LICENCE.md). The parts made by
others keep their own licences: see [LICENCES.md](LICENCES.md).
